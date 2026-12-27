package genderrecognition

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"mime"
	"mime/multipart"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

const testKey = "test-key-123"

var nameOK = `{"success":true,"name":"Alex Valen","gender":"Unisex","confidence":85,"remainingRequests":2999}`

var quotaBody = `{"error":{"code":"RATE_LIMIT_EXCEEDED","message":"You have exceeded your free tier limit of 300 requests.",` +
	`"detailedMessage":"Insufficient remaining requests. Required: 1, Available: 0",` +
	`"details":{"limit":300,"used":300,"reset_date":"2026-07-01T00:00:00.000Z"},` +
	`"suggested_action":"Please upgrade to a premium plan to continue using the API."}}`

var alex = Name{FirstName: "Alex", LastName: "Valen"}

// recorded is one request as the fake API received it.
type recorded struct {
	Method string
	Path   string
	Header http.Header
	Body   []byte
}

type formFile struct {
	Name        string
	ContentType string
	Data        []byte
}

// form parses a recorded multipart body into its files and plain fields.
func (r recorded) form(t *testing.T) (map[string]formFile, map[string]string) {
	t.Helper()
	mediaType, params, err := mime.ParseMediaType(r.Header.Get("Content-Type"))
	if err != nil || mediaType != "multipart/form-data" {
		t.Fatalf("content type %q is not multipart/form-data", r.Header.Get("Content-Type"))
	}
	reader := multipart.NewReader(bytes.NewReader(r.Body), params["boundary"])
	files, fields := map[string]formFile{}, map[string]string{}
	for {
		p, err := reader.NextPart()
		if err == io.EOF {
			break
		}
		if err != nil {
			t.Fatal(err)
		}
		data, _ := io.ReadAll(p)
		if p.FileName() != "" {
			files[p.FormName()] = formFile{p.FileName(), p.Header.Get("Content-Type"), data}
		} else {
			fields[p.FormName()] = string(data)
		}
	}
	return files, fields
}

type reply struct {
	Status int
	Body   string
	Header map[string]string
}

type fakeAPI struct {
	*httptest.Server
	mu       sync.Mutex
	requests []recorded
}

func (f *fakeAPI) count() int {
	f.mu.Lock()
	defer f.mu.Unlock()
	return len(f.requests)
}

func (f *fakeAPI) request(index int) recorded {
	f.mu.Lock()
	defer f.mu.Unlock()
	if index < 0 {
		index += len(f.requests)
	}
	return f.requests[index]
}

// newAPI starts a local fake API and a client that talks to it. The handler
// gets the number of the request, from 0.
func newAPI(t *testing.T, handler func(index int, r recorded) reply, options ...Option) (*Client, *fakeAPI) {
	t.Helper()
	api := &fakeAPI{}
	api.Server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		request := recorded{r.Method, r.URL.Path, r.Header.Clone(), body}
		api.mu.Lock()
		index := len(api.requests)
		api.requests = append(api.requests, request)
		api.mu.Unlock()
		answer := reply{Status: 200, Body: nameOK}
		if handler != nil {
			answer = handler(index, request)
		}
		if answer.Status == 0 {
			answer.Status = 200
		}
		if _, ok := answer.Header["Content-Type"]; !ok {
			w.Header().Set("Content-Type", "application/json")
		}
		for name, value := range answer.Header {
			w.Header().Set(name, value)
		}
		w.WriteHeader(answer.Status)
		io.WriteString(w, answer.Body)
	}))
	t.Cleanup(api.Close)
	client, err := NewClient(append([]Option{WithAPIKey(testKey), WithBaseURL(api.URL)}, options...)...)
	if err != nil {
		t.Fatal(err)
	}
	client.backoff = func(int) time.Duration { return time.Millisecond }
	return client, api
}

func wavBytes() []byte {
	data := make([]byte, 52)
	copy(data, "RIFF")
	copy(data[8:], "WAVEfmt ")
	return data
}

var (
	jpegBytes = []byte{0xff, 0xd8, 0xff, 0xe0, 0, 0x10, 'J', 'F', 'I', 'F', 0, 0}
	pngBytes  = []byte{0x89, 'P', 'N', 'G', 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 0}
	csvBytes  = []byte("firstName,lastName\nAlex,Valen\n")
)

func tempFile(t *testing.T, name string, data []byte) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), name)
	if err := os.WriteFile(path, data, 0o600); err != nil {
		t.Fatal(err)
	}
	return path
}

func wantInvalid(t *testing.T, err error, what string) {
	t.Helper()
	if !errors.Is(err, ErrInvalidArgument) {
		t.Fatalf("%s: got %v, want ErrInvalidArgument", what, err)
	}
}

func TestClientNeedsAnAPIKey(t *testing.T) {
	t.Setenv(APIKeyEnv, "")
	_, err := NewClient()
	if !errors.Is(err, ErrMissingAPIKey) || !strings.Contains(err.Error(), APIKeyEnv) {
		t.Fatalf("got %v", err)
	}
	if _, err := NewClient(WithAPIKey("   ")); !errors.Is(err, ErrMissingAPIKey) {
		t.Fatalf("blank key: got %v", err)
	}
	t.Setenv(APIKeyEnv, " from-env ")
	client, err := NewClient()
	if err != nil || client.apiKey != "from-env" {
		t.Fatalf("env key: %v", err)
	}
	if client.baseURL != DefaultBaseURL || client.timeout != 5*time.Minute || client.maxRetries != 2 {
		t.Fatalf("defaults: %s %s %d", client.baseURL, client.timeout, client.maxRetries)
	}
	// An explicit blank key does not fall back to the environment.
	if _, err := NewClient(WithAPIKey("")); !errors.Is(err, ErrMissingAPIKey) {
		t.Fatalf("explicit empty key: got %v", err)
	}
}

func TestBadClientOptionsAreRefused(t *testing.T) {
	bad := map[string]Option{
		"timeout 0":        WithTimeout(0),
		"negative timeout": WithTimeout(-time.Second),
		"negative retries": WithMaxRetries(-1),
		"ftp base URL":     WithBaseURL("ftp://example.com"),
		"key with newline": WithAPIKey("bad\nkey"),
	}
	for what, option := range bad {
		_, err := NewClient(WithAPIKey(testKey), option)
		wantInvalid(t, err, what)
	}
	client, err := NewClient(WithAPIKey(testKey), WithBaseURL(""))
	if err != nil || client.baseURL != DefaultBaseURL {
		t.Fatalf("empty base URL: %v", err)
	}
}

func TestBadCallOptionsAreRefusedBeforeAnyRequest(t *testing.T) {
	client, api := newAPI(t, nil)
	ctx := context.Background()
	_, err := client.GenderByName(ctx, alex, WithRequestTimeout(0))
	wantInvalid(t, err, "timeout 0")
	_, err = client.VoiceAge(ctx, FileFromBytes(wavBytes(), ""), WithRequestMaxRetries(-1))
	wantInvalid(t, err, "retries -1")
	_, err = client.ProcessCSVText(ctx, FileFromBytes(csvBytes, ""), WithRequestTimeout(-1))
	wantInvalid(t, err, "csv timeout")
	if api.count() != 0 {
		t.Fatalf("%d requests were sent", api.count())
	}
}

func TestNameEndpoints(t *testing.T) {
	client, api := newAPI(t, nil)
	ctx := context.Background()
	in := Name{FirstName: " Alex ", LastName: "Valen"}
	calls := []struct {
		path string
		call func() (any, error)
	}{
		{"/v1/voice-gender-recognition/api/name", func() (any, error) { return client.GenderByName(ctx, in) }},
		{"/v1/voice-gender-recognition/api/age", func() (any, error) { return client.AgeByName(ctx, in) }},
		{"/v1/voice-gender-recognition/api/ethnicity", func() (any, error) { return client.EthnicityByName(ctx, in) }},
		{"/v1/voice-gender-recognition/api/language", func() (any, error) { return client.LanguageByName(ctx, in) }},
	}
	for _, c := range calls {
		if _, err := c.call(); err != nil {
			t.Fatalf("%s: %v", c.path, err)
		}
		r := api.request(-1)
		if r.Method != "POST" || r.Path != c.path {
			t.Errorf("got %s %s, want POST %s", r.Method, r.Path, c.path)
		}
		want := map[string]string{
			"apiKey":       testKey,
			"Content-Type": "application/json",
			"Accept":       "application/json",
			"User-Agent":   "genderrecognition-go/" + Version,
		}
		for name, value := range want {
			if got := r.Header.Get(name); got != value {
				t.Errorf("%s: header %s = %q, want %q", c.path, name, got, value)
			}
		}
		var body map[string]any
		if err := json.Unmarshal(r.Body, &body); err != nil {
			t.Fatal(err)
		}
		if !reflect.DeepEqual(body, map[string]any{"firstName": "Alex", "lastName": "Valen"}) {
			t.Errorf("%s: body %s", c.path, r.Body)
		}
	}

	result, err := client.GenderByName(ctx, alex)
	if err != nil {
		t.Fatal(err)
	}
	if !result.Success || result.Name != "Alex Valen" || result.Gender != "Unisex" || result.Confidence != 85 {
		t.Errorf("result %+v", result)
	}
	if result.RemainingRequests == nil || *result.RemainingRequests != 2999 {
		t.Errorf("remaining requests %v", result.RemainingRequests)
	}
	if string(result.Raw) != nameOK {
		t.Errorf("raw %s", result.Raw)
	}
}

func TestNamesAreCheckedBeforeAnyRequest(t *testing.T) {
	client, api := newAPI(t, nil)
	ctx := context.Background()
	first := Name{FirstName: "Alex"}
	_, err := client.AgeByName(ctx, first)
	wantInvalid(t, err, "age")
	if !strings.Contains(err.Error(), "LastName is required") {
		t.Errorf("message %q", err)
	}
	_, err = client.EthnicityByName(ctx, first)
	wantInvalid(t, err, "ethnicity")
	_, err = client.LanguageByName(ctx, first)
	wantInvalid(t, err, "language")
	_, err = client.GenderByName(ctx, Name{LastName: "Valen"})
	wantInvalid(t, err, "gender without a first name")
	if api.count() != 0 {
		t.Fatalf("%d requests were sent", api.count())
	}
}

func TestGenderByNameWorksWithAFirstNameAlone(t *testing.T) {
	client, api := newAPI(t, nil)
	for _, name := range []Name{{FirstName: " Maria "}, {FirstName: "Maria", LastName: "  "}} {
		if _, err := client.GenderByName(context.Background(), name); err != nil {
			t.Fatal(err)
		}
		if got := string(api.request(-1).Body); got != `{"firstName":"Maria"}` {
			t.Errorf("body %s", got)
		}
	}
}

func TestVoiceModelPicksTheEndpoint(t *testing.T) {
	client, api := newAPI(t, func(int, recorded) reply {
		return reply{Body: `{"success":true,"gender":"female","confidence":97.5}`}
	})
	ctx := context.Background()
	wav := FileFromBytes(wavBytes(), "")
	want := []string{
		"/v1/voice-gender-recognition/api",
		"/v1/voice-gender-recognition/api",
		"/v1/voice-gender-recognition/api/v2",
		"/v1/voice-gender-recognition/api/v3",
	}
	for index, options := range [][]RequestOption{nil, {WithVoiceModel(VoiceModelV1)}, {WithVoiceModel(VoiceModelV2)}, {WithVoiceModel("v3")}} {
		result, err := client.GenderByVoice(ctx, wav, options...)
		if err != nil {
			t.Fatal(err)
		}
		if result.Gender != "female" || result.Confidence == nil || *result.Confidence != 97.5 {
			t.Errorf("result %+v", result)
		}
		if got := api.request(-1).Path; got != want[index] {
			t.Errorf("path %s, want %s", got, want[index])
		}
	}
	_, err := client.GenderByVoice(ctx, wav, WithVoiceModel("v4"))
	wantInvalid(t, err, "model v4")
	if api.count() != 4 {
		t.Fatalf("%d requests", api.count())
	}
}

func TestEveryFileEndpointUploadsToItsPathAndField(t *testing.T) {
	client, api := newAPI(t, func(int, recorded) reply { return reply{Body: `{"success":true}`} })
	ctx := context.Background()
	wav, jpeg, csv := FileFromBytes(wavBytes(), ""), FileFromBytes(jpegBytes, ""), FileFromBytes(csvBytes, "")
	calls := []struct {
		path, name, contentType string
		call                    func() error
	}{
		{"/v1/voice-gender-recognition/api", "audio.wav", "audio/wav", func() error { _, err := client.GenderByVoice(ctx, wav); return err }},
		{"/v1/voice-age/api", "audio.wav", "audio/wav", func() error { _, err := client.VoiceAge(ctx, wav); return err }},
		{"/v1/deep-voice-fake/api", "audio.wav", "audio/wav", func() error { _, err := client.DeepfakeVoiceDetection(ctx, wav); return err }},
		{"/v1/speech-emotion/api", "audio.wav", "audio/wav", func() error { _, err := client.SpeechEmotion(ctx, wav); return err }},
		{"/v1/audio/quality/api", "audio.wav", "audio/wav", func() error { _, err := client.AudioQuality(ctx, wav); return err }},
		{"/v1/image-gender/api", "image.jpg", "image/jpeg", func() error { _, err := client.GenderByImage(ctx, jpeg); return err }},
		{"/v1/image-gender/api/age", "image.jpg", "image/jpeg", func() error { _, err := client.AgeByImage(ctx, jpeg); return err }},
		{"/v1/voice-gender-recognition/api/csv/validate", "names.csv", "text/csv", func() error { _, err := client.ValidateCSV(ctx, csv); return err }},
		{"/v1/voice-gender-recognition/api/csv", "names.csv", "text/csv", func() error { _, err := client.ProcessCSV(ctx, csv); return err }},
	}
	for _, c := range calls {
		if err := c.call(); err != nil {
			t.Fatalf("%s: %v", c.path, err)
		}
		r := api.request(-1)
		if r.Method != "POST" || r.Path != c.path {
			t.Errorf("got %s %s, want POST %s", r.Method, r.Path, c.path)
		}
		if r.Header.Get("apiKey") != testKey || r.Header.Get("Accept") != "application/json" {
			t.Errorf("%s: headers %v", c.path, r.Header)
		}
		files, fields := r.form(t)
		file, ok := files["file"]
		if !ok || len(files) != 1 || len(fields) != 0 {
			t.Fatalf("%s: files %v fields %v", c.path, files, fields)
		}
		if file.Name != c.name || file.ContentType != c.contentType {
			t.Errorf("%s: sent %s (%s), want %s (%s)", c.path, file.Name, file.ContentType, c.name, c.contentType)
		}
	}
}

func TestPathReaderAndBytesInputs(t *testing.T) {
	client, api := newAPI(t, func(int, recorded) reply { return reply{Body: `{"success":true}`} })
	ctx := context.Background()
	path := tempFile(t, "call.wav", wavBytes())
	opened, err := os.Open(path)
	if err != nil {
		t.Fatal(err)
	}
	defer opened.Close()

	inputs := []struct {
		file              File
		name, contentType string
	}{
		{FileFromPath(path), "call.wav", "audio/wav"},
		{FileFromReader(opened, ""), "call.wav", "audio/wav"},
		{FileFromReader(bytes.NewReader(wavBytes()), "upload.mp3"), "upload.mp3", "audio/mpeg"},
		{FileFromReader(bytes.NewReader(wavBytes()), ""), "audio.wav", "audio/wav"},
		{FileFromBytes(wavBytes(), "memo.flac"), "memo.flac", "audio/flac"},
		{FileFromPath(path).WithFilename("renamed.ogg"), "renamed.ogg", "audio/ogg"},
		{FileFromBytes(wavBytes(), "clip.wav").WithContentType("audio/x-wav"), "clip.wav", "audio/x-wav"},
	}
	for _, in := range inputs {
		if _, err := client.VoiceAge(ctx, in.file); err != nil {
			t.Fatal(err)
		}
		files, _ := api.request(-1).form(t)
		file := files["file"]
		if file.Name != in.name || file.ContentType != in.contentType || !bytes.Equal(file.Data, wavBytes()) {
			t.Errorf("sent %s (%s, %d bytes), want %s (%s)", file.Name, file.ContentType, len(file.Data), in.name, in.contentType)
		}
	}

	_, err = client.VoiceAge(ctx, FileFromPath(filepath.Join(t.TempDir(), "no-such-file.wav")))
	if !errors.Is(err, os.ErrNotExist) {
		t.Errorf("missing file: got %v", err)
	}
}

func TestBadFileInputsAreRefusedBeforeAnyRequest(t *testing.T) {
	client, api := newAPI(t, nil)
	ctx := context.Background()
	_, err := client.GenderByImage(ctx, FileFromPath("https://example.com/photo.jpg"))
	wantInvalid(t, err, "web URL")
	if !strings.Contains(err.Error(), "GenderByVoiceURL") {
		t.Errorf("message %q", err)
	}
	_, err = client.ValidateCSV(ctx, FileFromPath("firstName,lastName\nAlex,Valen\n"))
	wantInvalid(t, err, "file contents as a path")
	if !strings.Contains(err.Error(), "file contents") {
		t.Errorf("message %q", err)
	}
	_, err = client.VoiceAge(ctx, File{})
	wantInvalid(t, err, "zero File")
	_, err = client.VoiceAge(ctx, FileFromReader(nil, "a.wav"))
	wantInvalid(t, err, "nil reader")
	_, err = client.SpeakerVerification(ctx, FileFromBytes(wavBytes(), ""), File{})
	wantInvalid(t, err, "zero candidate")
	if !strings.Contains(err.Error(), "candidate") {
		t.Errorf("message %q", err)
	}
	if api.count() != 0 {
		t.Fatalf("%d requests were sent", api.count())
	}
}

func TestGenderByVoiceURLSendsTheURLAsJSON(t *testing.T) {
	client, api := newAPI(t, func(int, recorded) reply { return reply{Body: `{"success":true,"gender":"male"}`} })
	ctx := context.Background()
	result, err := client.GenderByVoiceURL(ctx, " https://cdn.example.com/clip.mp3 ")
	if err != nil {
		t.Fatal(err)
	}
	if result.Gender != "male" || result.Confidence != nil {
		t.Errorf("result %+v", result)
	}
	r := api.request(0)
	if r.Path != "/v1/voice-gender-recognition/api/url" || string(r.Body) != `{"url":"https://cdn.example.com/clip.mp3"}` {
		t.Errorf("%s %s", r.Path, r.Body)
	}
	if r.Header.Get("Content-Type") != "application/json" {
		t.Errorf("content type %q", r.Header.Get("Content-Type"))
	}
	for _, bad := range []string{"ftp://example.com/a.wav", "", "https://example.com/a b.wav"} {
		_, err := client.GenderByVoiceURL(ctx, bad)
		wantInvalid(t, err, bad)
	}
	if api.count() != 1 {
		t.Fatalf("%d requests", api.count())
	}
}

func TestSpeakerVerificationSendsReferenceAndCandidate(t *testing.T) {
	body := `{"success":true,"same_speaker":true,"similarity":91.2,"threshold":70,` +
		`"reference_audio":{"duration":3.1,"sample_rate":16000},"candidate_audio":{"duration":2.5,"sample_rate":16000}}`
	client, api := newAPI(t, func(int, recorded) reply { return reply{Body: body} })
	result, err := client.SpeakerVerification(context.Background(), FileFromBytes(wavBytes(), ""), FileFromBytes(wavBytes(), "candidate.wav"))
	if err != nil {
		t.Fatal(err)
	}
	if !result.SameSpeaker || result.Similarity != 91.2 || result.Threshold != 70 || result.CandidateAudio.Duration != 2.5 {
		t.Errorf("result %+v", result)
	}
	r := api.request(0)
	files, fields := r.form(t)
	if r.Path != "/v1/speaker-verification/api" || len(files) != 2 || len(fields) != 0 {
		t.Fatalf("%s files %v fields %v", r.Path, files, fields)
	}
	if files["reference"].Name != "audio.wav" || files["candidate"].Name != "candidate.wav" {
		t.Errorf("names %q %q", files["reference"].Name, files["candidate"].Name)
	}
}

func TestProcessCSVReturnsJSONAndCSVText(t *testing.T) {
	const csvOut = "firstName,lastName,gender\nAlex,Valen,Unisex\n"
	jsonOut := `{"success":true,"data":[{"firstName":"Alex","lastName":"Valen","gender":"Unisex","genderProbability":85,"age":null}],` +
		`"summary":{"totalRows":1,"processedRows":1,"remainingRequests":5}}`
	client, api := newAPI(t, func(_ int, r recorded) reply {
		if strings.Contains(string(r.Body), `name="responseFormat"`) {
			return reply{Body: csvOut, Header: map[string]string{"Content-Type": "text/csv"}}
		}
		return reply{Body: jsonOut}
	})
	ctx := context.Background()
	result, err := client.ProcessCSV(ctx, FileFromBytes(csvBytes, "names.csv"))
	if err != nil {
		t.Fatal(err)
	}
	if result.Summary.RemainingRequests != 5 || result.Summary.ProcessedRows != 1 || len(result.Data) != 1 {
		t.Fatalf("result %+v", result)
	}
	if row := result.Data[0]; row["gender"] != "Unisex" || row["genderProbability"] != 85.0 || row["age"] != nil {
		t.Errorf("row %v", row)
	}
	text, err := client.ProcessCSVText(ctx, FileFromBytes(csvBytes, "names.csv"))
	if err != nil || text != csvOut {
		t.Fatalf("text %q, %v", text, err)
	}

	if _, fields := api.request(0).form(t); len(fields) != 0 {
		t.Errorf("JSON call sent fields %v", fields)
	}
	r := api.request(1)
	files, fields := r.form(t)
	if r.Path != "/v1/voice-gender-recognition/api/csv" || fields["responseFormat"] != "csv" || len(fields) != 1 {
		t.Errorf("%s fields %v", r.Path, fields)
	}
	if file := files["file"]; file.Name != "names.csv" || file.ContentType != "text/csv" || !bytes.Equal(file.Data, csvBytes) {
		t.Errorf("file %+v", file)
	}
	if got := r.Header.Get("Accept"); got != "text/csv, application/json" {
		t.Errorf("accept %q", got)
	}
}

func TestValidateCSVResult(t *testing.T) {
	body := `{"success":true,"csvInfo":{"rowCount":2,"headers":["firstName","lastName"],"sampleData":[{"firstName":"Alex","lastName":"Valen"}]},` +
		`"userInfo":{"remainingRequests":40,"canProcess":true}}`
	client, _ := newAPI(t, func(int, recorded) reply { return reply{Body: body} })
	result, err := client.ValidateCSV(context.Background(), FileFromBytes(csvBytes, ""))
	if err != nil {
		t.Fatal(err)
	}
	if result.CSVInfo.RowCount != 2 || !reflect.DeepEqual(result.CSVInfo.Headers, []string{"firstName", "lastName"}) ||
		result.CSVInfo.SampleData[0]["firstName"] != "Alex" || result.UserInfo.RemainingRequests != 40 || !result.UserInfo.CanProcess {
		t.Errorf("result %+v", result)
	}
}

func TestAccountGetsTheCreditsLeft(t *testing.T) {
	body := `{"success":true,"remainingRequests":135}`
	client, api := newAPI(t, func(int, recorded) reply { return reply{Body: body} },
		WithHeader("Content-Type", "text/plain"))
	result, err := client.Account(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	if !result.Success || result.RemainingRequests == nil || *result.RemainingRequests != 135 || string(result.Raw) != body {
		t.Errorf("result %+v", result)
	}
	r := api.request(0)
	if r.Method != "GET" || r.Path != "/v1/account" || len(r.Body) != 0 {
		t.Errorf("got %s %s with body %q, want GET /v1/account without a body", r.Method, r.Path, r.Body)
	}
	if r.Header.Get("apiKey") != testKey || r.Header.Get("User-Agent") != "genderrecognition-go/"+Version {
		t.Errorf("headers %v", r.Header)
	}
	for _, name := range []string{"Content-Type", "Content-Length"} {
		if values, ok := r.Header[name]; ok {
			t.Errorf("%s was sent: %q", name, values)
		}
	}
}

func TestAccountWithAnInvalidKeyIsAnAuthenticationError(t *testing.T) {
	client, api := newAPI(t, func(int, recorded) reply {
		return reply{Status: 401, Body: `{"error":"Invalid API key","code":"INVALID_API_KEY"}`}
	})
	_, err := client.Account(context.Background())
	var auth *AuthenticationError
	if !errors.As(err, &auth) {
		t.Fatalf("got %T %v", err, err)
	}
	if auth.StatusCode != 401 || auth.Message != "Invalid API key" || auth.Code != "INVALID_API_KEY" || api.count() != 1 {
		t.Errorf("%+v after %d requests", auth.APIError, api.count())
	}
}

func TestHTTPErrorsBecomeTypedErrors(t *testing.T) {
	cases := []struct {
		status  int
		body    string
		message string
		is      func(error) bool
	}{
		{400, `{"error":"First name is required"}`, "First name is required", isType[*BadRequestError]},
		{401, `{"error":"API key is required"}`, "API key is required", isType[*AuthenticationError]},
		{404, `{"error":"Invalid API key"}`, "Invalid API key", isType[*AuthenticationError]},
		{404, `{"error":"Not found"}`, "Not found", isType[*NotFoundError]},
		{402, quotaBody, "You have exceeded your free tier limit of 300 requests.", isType[*QuotaExceededError]},
		{400, quotaBody, "You have exceeded your free tier limit of 300 requests.", isType[*QuotaExceededError]},
		{400, `{"error":"Insufficient remaining requests. Required: 9, Available: 2"}`, "Insufficient remaining requests. Required: 9, Available: 2", isType[*QuotaExceededError]},
		{403, `{"error":"Forbidden by proxy"}`, "Forbidden by proxy", isType[*BadRequestError]},
		{413, `{"message":"File too large"}`, "File too large", isType[*BadRequestError]},
		{429, `{"error":"Too many requests"}`, "Too many requests", isType[*RateLimitError]},
		{500, `{"error":{"code":"ML_DOWN"}}`, "ML_DOWN", isType[*InternalServerError]},
		{503, `upstream is down`, "Request failed with HTTP 503: upstream is down", isType[*InternalServerError]},
		{502, `<html>Bad gateway</html>`, "Request failed with HTTP 502", isType[*InternalServerError]},
	}
	for _, c := range cases {
		client, _ := newAPI(t, func(int, recorded) reply { return reply{Status: c.status, Body: c.body} }, WithMaxRetries(0))
		_, err := client.GenderByName(context.Background(), alex)
		if err == nil || !c.is(err) {
			t.Errorf("%d %s: got %T %v", c.status, c.body, err, err)
			continue
		}
		var apiError *APIError
		if !errors.As(err, &apiError) {
			t.Errorf("%d: %T does not unwrap to *APIError", c.status, err)
			continue
		}
		if apiError.StatusCode != c.status || apiError.Message != c.message {
			t.Errorf("%d: status %d message %q, want %q", c.status, apiError.StatusCode, apiError.Message, c.message)
		}
		if !strings.Contains(err.Error(), c.message) || !strings.Contains(err.Error(), fmt.Sprint(c.status)) {
			t.Errorf("%d: Error() = %q", c.status, err.Error())
		}
		if !reflect.DeepEqual(apiError.Body, parseLoose([]byte(c.body))) {
			t.Errorf("%d: body %v", c.status, apiError.Body)
		}
	}

	client, _ := newAPI(t, func(int, recorded) reply { return reply{Status: 402, Body: quotaBody} })
	_, err := client.VoiceAge(context.Background(), FileFromBytes(wavBytes(), ""))
	var quota *QuotaExceededError
	if !errors.As(err, &quota) {
		t.Fatalf("got %T %v", err, err)
	}
	if quota.Code != "RATE_LIMIT_EXCEEDED" ||
		quota.DetailedMessage != "Insufficient remaining requests. Required: 1, Available: 0" ||
		quota.SuggestedAction != "Please upgrade to a premium plan to continue using the API." ||
		quota.Details["limit"] != 300.0 || quota.Details["reset_date"] != "2026-07-01T00:00:00.000Z" {
		t.Errorf("quota error %+v", quota.APIError)
	}
	if !strings.HasPrefix(quota.Header.Get("Content-Type"), "application/json") {
		t.Errorf("headers %v", quota.Header)
	}
	var auth *AuthenticationError
	if errors.As(err, &auth) {
		t.Error("a quota error matched *AuthenticationError")
	}
}

func isType[T error](err error) bool {
	var target T
	return errors.As(err, &target)
}

func TestRetriesHonourRetryAfterThenSucceed(t *testing.T) {
	client, api := newAPI(t, func(index int, _ recorded) reply {
		switch index {
		case 0:
			return reply{Status: 503, Body: `{"error":"busy"}`}
		case 1:
			return reply{Status: 429, Body: `{"error":"slow down"}`, Header: map[string]string{"Retry-After": "0.2"}}
		}
		return reply{Body: nameOK}
	})
	client.backoff = func(int) time.Duration { return 5 * time.Millisecond }
	start := time.Now()
	result, err := client.GenderByName(context.Background(), alex)
	if err != nil || result.Gender != "Unisex" {
		t.Fatalf("%+v %v", result, err)
	}
	if api.count() != 3 {
		t.Fatalf("%d requests", api.count())
	}
	if elapsed := time.Since(start); elapsed < 200*time.Millisecond || elapsed > 3*time.Second {
		t.Errorf("waited %s, want about 200ms for Retry-After", elapsed)
	}
	if !bytes.Equal(api.request(0).Body, api.request(2).Body) {
		t.Error("the retry did not send the same body")
	}
}

func TestEveryRetryStatusIsRetriedAndOthersAreNot(t *testing.T) {
	for _, status := range []int{408, 429, 500, 502, 503, 504} {
		client, api := newAPI(t, func(index int, _ recorded) reply {
			if index == 0 {
				return reply{Status: status, Body: `{"error":"x"}`}
			}
			return reply{Body: nameOK}
		})
		if _, err := client.GenderByName(context.Background(), alex); err != nil || api.count() != 2 {
			t.Errorf("%d: %v after %d requests", status, err, api.count())
		}
	}
	for _, status := range []int{400, 401, 402, 403, 404, 422, 501} {
		client, api := newAPI(t, func(int, recorded) reply { return reply{Status: status, Body: `{"error":"x"}`} })
		if _, err := client.GenderByName(context.Background(), alex); err == nil || api.count() != 1 {
			t.Errorf("%d: %v after %d requests", status, err, api.count())
		}
	}
}

func TestMaxRetriesPerClientAndPerCall(t *testing.T) {
	client, api := newAPI(t, func(int, recorded) reply { return reply{Status: 500, Body: `{"error":"down"}`} })
	ctx := context.Background()
	if _, err := client.GenderByName(ctx, alex); !isType[*InternalServerError](err) || api.count() != 3 {
		t.Fatalf("default: %v after %d requests", err, api.count())
	}
	if _, err := client.GenderByName(ctx, alex, WithRequestMaxRetries(0)); !isType[*InternalServerError](err) || api.count() != 4 {
		t.Fatalf("0 retries: %v after %d requests", err, api.count())
	}
	if _, err := client.GenderByName(ctx, alex, WithRequestMaxRetries(1)); !isType[*InternalServerError](err) || api.count() != 6 {
		t.Fatalf("1 retry: %v after %d requests", err, api.count())
	}
}

func TestProcessCSVDoesNotRetryUnlessAsked(t *testing.T) {
	client, api := newAPI(t, func(int, recorded) reply { return reply{Status: 500, Body: `{"error":"down"}`} })
	ctx := context.Background()
	csv := FileFromBytes(csvBytes, "")
	if _, err := client.ProcessCSV(ctx, csv); !isType[*InternalServerError](err) || api.count() != 1 {
		t.Fatalf("json: %v after %d requests", err, api.count())
	}
	if _, err := client.ProcessCSVText(ctx, csv); !isType[*InternalServerError](err) || api.count() != 2 {
		t.Fatalf("text: %v after %d requests", err, api.count())
	}
	if _, err := client.ProcessCSV(ctx, csv, WithRequestMaxRetries(1)); !isType[*InternalServerError](err) || api.count() != 4 {
		t.Fatalf("asked: %v after %d requests", err, api.count())
	}
	if _, err := client.ProcessCSVText(ctx, csv, WithRequestMaxRetries(1)); !isType[*InternalServerError](err) || api.count() != 6 {
		t.Fatalf("text asked: %v after %d requests", err, api.count())
	}
	if _, err := client.ValidateCSV(ctx, csv); !isType[*InternalServerError](err) || api.count() != 9 {
		t.Fatalf("validate: %v after %d requests", err, api.count())
	}
}

// dropServer closes the first `drops` connections without answering.
func dropServer(t *testing.T, drops int32) (*httptest.Server, *atomic.Int32) {
	t.Helper()
	calls := &atomic.Int32{}
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		io.Copy(io.Discard, r.Body)
		if calls.Add(1) <= drops {
			conn, _, err := w.(http.Hijacker).Hijack()
			if err == nil {
				conn.Close()
			}
			return
		}
		w.Header().Set("Content-Type", "application/json")
		io.WriteString(w, nameOK)
	}))
	t.Cleanup(server.Close)
	return server, calls
}

func TestDroppedConnectionIsRetriedThenReported(t *testing.T) {
	server, calls := dropServer(t, 1)
	client, _ := NewClient(WithAPIKey(testKey), WithBaseURL(server.URL))
	client.backoff = func(int) time.Duration { return time.Millisecond }
	if _, err := client.GenderByName(context.Background(), alex); err != nil || calls.Load() != 2 {
		t.Fatalf("%v after %d calls", err, calls.Load())
	}

	server, calls = dropServer(t, 100)
	client, _ = NewClient(WithAPIKey(testKey), WithBaseURL(server.URL), WithMaxRetries(1))
	client.backoff = func(int) time.Duration { return time.Millisecond }
	_, err := client.GenderByName(context.Background(), alex)
	var connection *ConnectionError
	if !errors.As(err, &connection) || isType[*TimeoutError](err) {
		t.Fatalf("got %T %v", err, err)
	}
	if !strings.HasPrefix(connection.Message, "Could not reach "+server.URL+": ") || errors.Unwrap(connection) == nil {
		t.Errorf("message %q", connection.Message)
	}
	if calls.Load() != 2 {
		t.Errorf("%d calls, want 2", calls.Load())
	}

	// Nothing listens here at all.
	listener, _ := net.Listen("tcp", "127.0.0.1:0")
	address := listener.Addr().String()
	listener.Close()
	client, _ = NewClient(WithAPIKey(testKey), WithBaseURL("http://"+address), WithMaxRetries(0))
	if _, err := client.GenderByName(context.Background(), alex); !isType[*ConnectionError](err) {
		t.Fatalf("refused connection: got %T %v", err, err)
	}
}

func slowAPI(t *testing.T, delay time.Duration) (*Client, *fakeAPI) {
	return newAPI(t, func(int, recorded) reply {
		time.Sleep(delay)
		return reply{Body: nameOK}
	})
}

func TestSlowAnswerTimesOutWithoutARetry(t *testing.T) {
	client, api := slowAPI(t, 600*time.Millisecond)
	_, err := client.GenderByName(context.Background(), alex, WithRequestTimeout(150*time.Millisecond))
	var timeout *TimeoutError
	if !errors.As(err, &timeout) || !isType[*ConnectionError](err) {
		t.Fatalf("got %T %v", err, err)
	}
	if timeout.Message != "No response within 150ms." || !timeout.Timeout() || !errors.Is(err, context.DeadlineExceeded) {
		t.Errorf("timeout error %q", timeout.Message)
	}
	if api.count() != 1 {
		t.Errorf("%d requests, want 1", api.count())
	}

	client, api = slowAPI(t, 600*time.Millisecond)
	client.timeout = 100 * time.Millisecond
	if _, err := client.VoiceAge(context.Background(), FileFromBytes(wavBytes(), "")); !isType[*TimeoutError](err) || api.count() != 1 {
		t.Fatalf("client timeout: %T %v after %d requests", err, err, api.count())
	}
}

func TestContextCancelsTheRequestAndTheWaitBetweenRetries(t *testing.T) {
	client, api := slowAPI(t, 600*time.Millisecond)
	ctx, cancel := context.WithCancel(context.Background())
	time.AfterFunc(100*time.Millisecond, cancel)
	_, err := client.GenderByName(ctx, alex)
	if !errors.Is(err, context.Canceled) || isType[*TimeoutError](err) || isType[*ConnectionError](err) {
		t.Fatalf("got %T %v", err, err)
	}
	if _, err := client.GenderByName(ctx, alex); !errors.Is(err, context.Canceled) {
		t.Fatalf("already cancelled: got %v", err)
	}
	if api.count() != 1 {
		t.Errorf("%d requests, want 1", api.count())
	}

	// The caller's own deadline is reported as the context's error, not as a TimeoutError.
	client, _ = slowAPI(t, 600*time.Millisecond)
	ctx, cancel = context.WithTimeout(context.Background(), 100*time.Millisecond)
	defer cancel()
	if _, err := client.GenderByName(ctx, alex); !errors.Is(err, context.DeadlineExceeded) || isType[*TimeoutError](err) {
		t.Fatalf("context deadline: got %T %v", err, err)
	}

	client, api = newAPI(t, func(int, recorded) reply {
		return reply{Status: 503, Body: `{"error":"busy"}`, Header: map[string]string{"Retry-After": "30"}}
	})
	ctx, cancel = context.WithTimeout(context.Background(), 150*time.Millisecond)
	defer cancel()
	start := time.Now()
	if _, err := client.GenderByName(ctx, alex); !errors.Is(err, context.DeadlineExceeded) {
		t.Fatalf("wait: got %v", err)
	}
	if time.Since(start) > 5*time.Second || api.count() != 1 {
		t.Errorf("waited %s, %d requests", time.Since(start), api.count())
	}
}

func TestSuccessBodiesThatAreNotJSON(t *testing.T) {
	client, _ := newAPI(t, func(index int, _ recorded) reply {
		return reply{Body: []string{"<html>hello</html>", "", `{"success":true,"confidence":"high"}`}[index]}
	})
	ctx := context.Background()
	_, err := client.GenderByName(ctx, alex)
	var apiError *APIError
	if !errors.As(err, &apiError) || apiError.StatusCode != 200 || apiError.Body != "<html>hello</html>" {
		t.Fatalf("not JSON: got %T %v", err, err)
	}
	result, err := client.GenderByName(ctx, alex)
	if err != nil || result == nil || result.Success || result.Gender != "" {
		t.Fatalf("empty body: %+v %v", result, err)
	}
	_, err = client.GenderByName(ctx, alex)
	if !errors.As(err, &apiError) || apiError.StatusCode != 200 || !strings.Contains(apiError.Message, "shape") {
		t.Fatalf("wrong shape: got %T %v", err, err)
	}
}

func TestUnknownFieldsDoNotBreakParsing(t *testing.T) {
	body := `{"success":true,"quality_score":null,"quality_label":null,"mos_score":3.4,"new_field":{"a":[1,2]},` +
		`"speech":{"detected":true,"duration":4.2,"ratio":88.5,"extra":1},"noise":{"level":"low","snr_db":null},` +
		`"volume":{"too_quiet":false,"rms_dbfs":-21.4},"clipping":{"detected":false,"ratio":0},` +
		`"audio":{"duration":4.8,"sample_rate":16000,"channels":1},"message":"ok"}`
	client, _ := newAPI(t, func(int, recorded) reply { return reply{Body: body} })
	result, err := client.AudioQuality(context.Background(), FileFromBytes(wavBytes(), ""))
	if err != nil {
		t.Fatal(err)
	}
	if result.QualityScore != nil || result.QualityLabel != nil || result.MOSScore == nil || *result.MOSScore != 3.4 {
		t.Errorf("scores %+v", result)
	}
	if !result.Speech.Detected || *result.Speech.Ratio != 88.5 || *result.Noise.Level != "low" || result.Noise.SNRdB != nil ||
		result.Volume.RMSdBFS != -21.4 || result.Audio.SampleRate != 16000 || result.Message != "ok" || result.RemainingRequests != nil {
		t.Errorf("result %+v", result)
	}
	var raw map[string]any
	if err := json.Unmarshal(result.Raw, &raw); err != nil || raw["new_field"] == nil {
		t.Errorf("raw %s", result.Raw)
	}
}

func TestOtherResultTypes(t *testing.T) {
	bodies := map[string]string{
		"/v1/voice-age/api":                          `{"success":true,"estimated_age_years":34.5,"confidence":80,"probabilities":{"male":70,"female":25,"child":5}}`,
		"/v1/deep-voice-fake/api":                    `{"success":true,"prediction":"fake","confidence":92,"probabilities":{"real":8,"fake":92}}`,
		"/v1/speech-emotion/api":                     `{"success":true,"predicted_emotion":"happy","confidence":61,"expressions":{"happy":61,"sad":4}}`,
		"/v1/image-gender/api":                       `{"success":true,"detections":[{"category":"face","gender":"female","probability":97,"box":[1,2,3,4]}]}`,
		"/v1/image-gender/api/age":                   `{"success":true,"detections":[{"age":31,"probability":88}]}`,
		"/v1/voice-gender-recognition/api/ethnicity": `{"success":true,"name":"Alex Valen","ethnicity":null,"confidence":0}`,
		"/v1/voice-gender-recognition/api/age":       `{"success":true,"name":"Alex Valen","age":41,"confidence":60}`,
		"/v1/voice-gender-recognition/api/language":  `{"success":true,"name":"Alex Valen","language":"English","confidence":90}`,
	}
	client, _ := newAPI(t, func(_ int, r recorded) reply { return reply{Body: bodies[r.Path]} })
	ctx := context.Background()
	wav, jpeg := FileFromBytes(wavBytes(), ""), FileFromBytes(jpegBytes, "")

	if r, err := client.VoiceAge(ctx, wav); err != nil || r.EstimatedAgeYears != 34.5 || r.Probabilities["child"] != 5 {
		t.Errorf("voice age %+v %v", r, err)
	}
	if r, err := client.DeepfakeVoiceDetection(ctx, wav); err != nil || r.Prediction != "fake" || *r.Confidence != 92 || r.Probabilities["real"] != 8 {
		t.Errorf("deepfake %+v %v", r, err)
	}
	if r, err := client.SpeechEmotion(ctx, wav); err != nil || r.PredictedEmotion != "happy" || r.Expressions["sad"] != 4 {
		t.Errorf("emotion %+v %v", r, err)
	}
	if r, err := client.GenderByImage(ctx, jpeg); err != nil || len(r.Detections) != 1 || r.Detections[0].Gender != "female" || r.Detections[0].Probability != 97 {
		t.Errorf("image gender %+v %v", r, err)
	}
	if r, err := client.AgeByImage(ctx, jpeg); err != nil || len(r.Detections) != 1 || r.Detections[0].Age != 31 {
		t.Errorf("image age %+v %v", r, err)
	}
	if r, err := client.EthnicityByName(ctx, alex); err != nil || r.Ethnicity != nil || r.Confidence != 0 {
		t.Errorf("ethnicity %+v %v", r, err)
	}
	if r, err := client.AgeByName(ctx, alex); err != nil || r.Age != 41 {
		t.Errorf("age %+v %v", r, err)
	}
	if r, err := client.LanguageByName(ctx, alex); err != nil || r.Language != "English" {
		t.Errorf("language %+v %v", r, err)
	}
}

func TestExtraHeadersNeverReplaceTheKeyAndBaseURLMayEndWithASlash(t *testing.T) {
	client, api := newAPI(t, nil)
	custom, err := NewClient(
		WithAPIKey(testKey), WithBaseURL(api.URL+"//"),
		WithHeader("X-Trace", "abc"), WithHeader("user-agent", "my-app/2"),
		WithHeader("APIKEY", "other"), WithHeader("Content-Type", "text/plain"),
		WithHTTPClient(&http.Client{Transport: client.httpClient.Transport}),
	)
	if err != nil {
		t.Fatal(err)
	}
	ctx := context.Background()
	if _, err := custom.GenderByName(ctx, alex); err != nil {
		t.Fatal(err)
	}
	if _, err := custom.VoiceAge(ctx, FileFromBytes(wavBytes(), "")); err != nil {
		t.Fatal(err)
	}
	if api.request(0).Path != "/v1/voice-gender-recognition/api/name" {
		t.Errorf("path %s", api.request(0).Path)
	}
	for index := range 2 {
		r := api.request(index)
		if got := r.Header.Values("apiKey"); !reflect.DeepEqual(got, []string{testKey}) {
			t.Errorf("key header %v", got)
		}
		if r.Header.Get("X-Trace") != "abc" || r.Header.Get("User-Agent") != "my-app/2" {
			t.Errorf("headers %v", r.Header)
		}
	}
	if got := api.request(0).Header.Get("Content-Type"); got != "application/json" {
		t.Errorf("content type %q", got)
	}
	if got := api.request(1).Header.Get("Content-Type"); !strings.HasPrefix(got, "multipart/form-data; boundary=") {
		t.Errorf("content type %q", got)
	}
}

func TestRedirectsAreNotFollowed(t *testing.T) {
	client, api := newAPI(t, func(int, recorded) reply {
		return reply{Status: 308, Header: map[string]string{"Location": "https://elsewhere.example/v1"}}
	})
	_, err := client.GenderByName(context.Background(), alex)
	var apiError *APIError
	if !errors.As(err, &apiError) || apiError.StatusCode != 308 {
		t.Fatalf("got %T %v", err, err)
	}
	if apiError.Message != "The API redirected to https://elsewhere.example/v1. Check the base URL." {
		t.Errorf("message %q", apiError.Message)
	}
	if api.count() != 1 {
		t.Errorf("%d requests", api.count())
	}
}

// The header is written as "apiKey", exactly as the API documents it.
func TestTheKeyHeaderNameIsSentAsDocumented(t *testing.T) {
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	lines := make(chan []string, 1)
	go func() {
		conn, err := listener.Accept()
		if err != nil {
			return
		}
		defer conn.Close()
		reader := bufio.NewReader(conn)
		var head []string
		for {
			line, err := reader.ReadString('\n')
			if err != nil || strings.TrimSpace(line) == "" {
				break
			}
			head = append(head, strings.TrimSpace(line))
		}
		lines <- head
		io.WriteString(conn, "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}")
	}()
	client, _ := NewClient(WithAPIKey(testKey), WithBaseURL("http://"+listener.Addr().String()), WithMaxRetries(0))
	if _, err := client.GenderByName(context.Background(), alex); err != nil {
		t.Fatal(err)
	}
	head := <-lines
	if head[0] != "POST /v1/voice-gender-recognition/api/name HTTP/1.1" {
		t.Errorf("request line %q", head[0])
	}
	found := false
	for _, line := range head {
		found = found || line == "apiKey: "+testKey
	}
	if !found {
		t.Errorf("no apiKey header line in %q", head)
	}
}

func TestRetryDelay(t *testing.T) {
	client := &Client{backoff: func(int) time.Duration { return 7 * time.Millisecond }}
	header := func(value string) http.Header { return http.Header{"Retry-After": {value}} }
	exact := map[string]time.Duration{
		"0":        0,
		"2":        2 * time.Second,
		"1.5":      1500 * time.Millisecond,
		"120":      60 * time.Second, // capped
		"-3":       7 * time.Millisecond,
		"soon":     7 * time.Millisecond,
		"Infinity": 7 * time.Millisecond,
		"":         7 * time.Millisecond,
	}
	for value, want := range exact {
		if got := client.retryDelay(header(value), 0); got != want {
			t.Errorf("Retry-After %q: %s, want %s", value, got, want)
		}
	}
	if got := client.retryDelay(http.Header{}, 0); got != 7*time.Millisecond {
		t.Errorf("no header: %s", got)
	}
	in10 := time.Now().Add(10 * time.Second).UTC().Format(http.TimeFormat)
	if got := client.retryDelay(header(in10), 0); got < 8*time.Second || got > 10*time.Second {
		t.Errorf("date in 10 s: %s", got)
	}
	far := time.Now().Add(time.Hour).UTC().Format(http.TimeFormat)
	if got := client.retryDelay(header(far), 0); got != 60*time.Second {
		t.Errorf("date in 1 h: %s", got)
	}
	past := time.Now().Add(-time.Hour).UTC().Format(http.TimeFormat)
	if got := client.retryDelay(header(past), 0); got != 7*time.Millisecond {
		t.Errorf("date in the past: %s", got)
	}
}

func TestBackoffGrowsAndIsCapped(t *testing.T) {
	bounds := []struct{ attempt, low, high int }{{0, 375, 625}, {1, 750, 1250}, {2, 1500, 2500}, {4, 6000, 10000}, {10, 6000, 10000}}
	for _, b := range bounds {
		for range 50 {
			got := backoff(b.attempt)
			if got < time.Duration(b.low)*time.Millisecond || got > time.Duration(b.high)*time.Millisecond {
				t.Fatalf("attempt %d: %s outside %d–%d ms", b.attempt, got, b.low, b.high)
			}
		}
	}
}
