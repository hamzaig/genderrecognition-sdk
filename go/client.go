package genderrecognition

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"regexp"
	"strings"
	"time"
)

const (
	// DefaultBaseURL is the address of the API.
	DefaultBaseURL = "https://api.genderrecognition.com"
	// APIKeyEnv is the environment variable read when no API key option is given.
	APIKeyEnv = "GENDERRECOGNITION_API_KEY"
	// DefaultTimeout is how long each attempt may take.
	DefaultTimeout = 5 * time.Minute
	// DefaultMaxRetries is how often a failed request is sent again.
	DefaultMaxRetries = 2
)

// Client calls the GenderRecognition.com API. Make one with NewClient. A
// Client is safe for use by several goroutines at once.
//
// Results are model estimates, not facts about a person.
type Client struct {
	apiKey     string
	baseURL    string
	timeout    time.Duration
	maxRetries int
	httpClient *http.Client
	header     http.Header
	backoff    func(attempt int) time.Duration
}

type clientConfig struct {
	apiKey     *string
	baseURL    string
	timeout    *time.Duration
	maxRetries *int
	httpClient *http.Client
	header     http.Header
}

// Option configures a Client in NewClient.
type Option func(*clientConfig)

// WithAPIKey sets the API key. Without it the key is read from the
// GENDERRECOGNITION_API_KEY environment variable.
func WithAPIKey(apiKey string) Option {
	return func(c *clientConfig) { c.apiKey = &apiKey }
}

// WithBaseURL sets the API address. The default is DefaultBaseURL.
func WithBaseURL(baseURL string) Option {
	return func(c *clientConfig) { c.baseURL = baseURL }
}

// WithTimeout sets how long each attempt may take. The default is 5 minutes.
func WithTimeout(timeout time.Duration) Option {
	return func(c *clientConfig) { c.timeout = &timeout }
}

// WithMaxRetries sets how often a request is sent again after a connection
// error or HTTP 408, 429, 500, 502, 503 or 504. The default is 2. ProcessCSV
// and ProcessCSVText do not retry unless asked per call.
func WithMaxRetries(maxRetries int) Option {
	return func(c *clientConfig) { c.maxRetries = &maxRetries }
}

// WithHTTPClient sets the *http.Client to send requests with, for example for
// a proxy or a custom transport. The client is copied, and the copy does not
// follow redirects.
func WithHTTPClient(httpClient *http.Client) Option {
	return func(c *clientConfig) { c.httpClient = httpClient }
}

// WithHeader adds a header that is sent with every request. It may replace
// Accept and User-Agent, but never the API key or the content type.
func WithHeader(name, value string) Option {
	return func(c *clientConfig) {
		if c.header == nil {
			c.header = http.Header{}
		}
		c.header.Set(name, value)
	}
}

var baseURLPattern = regexp.MustCompile(`(?i)^https?://[^/\s]+`)

// NewClient makes a Client. The API key comes from WithAPIKey or the
// GENDERRECOGNITION_API_KEY environment variable; without one NewClient
// returns an error that wraps ErrMissingAPIKey.
func NewClient(options ...Option) (*Client, error) {
	var config clientConfig
	for _, option := range options {
		if option != nil {
			option(&config)
		}
	}

	apiKey := os.Getenv(APIKeyEnv)
	if config.apiKey != nil {
		apiKey = *config.apiKey
	}
	apiKey = strings.TrimSpace(apiKey)
	if apiKey == "" {
		return nil, fmt.Errorf("%w. Pass WithAPIKey or set the %s environment variable. "+
			"Get a free key at https://www.genderrecognition.com/key", ErrMissingAPIKey, APIKeyEnv)
	}
	if strings.ContainsFunc(apiKey, func(r rune) bool { return r < 0x20 || r == 0x7f }) {
		return nil, invalidArgument("the API key contains a control character and cannot be sent as a header.")
	}

	baseURL := strings.TrimSpace(config.baseURL)
	if baseURL == "" {
		baseURL = DefaultBaseURL
	}
	baseURL = strings.TrimRight(baseURL, "/")
	if !baseURLPattern.MatchString(baseURL) {
		return nil, invalidArgument("the base URL must be an http or https URL.")
	}

	client := &Client{
		apiKey:     apiKey,
		baseURL:    baseURL,
		timeout:    DefaultTimeout,
		maxRetries: DefaultMaxRetries,
		header:     config.header.Clone(),
		backoff:    backoff,
	}
	if config.timeout != nil {
		if err := checkTimeout(*config.timeout); err != nil {
			return nil, err
		}
		client.timeout = *config.timeout
	}
	if config.maxRetries != nil {
		if err := checkRetries(*config.maxRetries); err != nil {
			return nil, err
		}
		client.maxRetries = *config.maxRetries
	}

	httpClient := &http.Client{}
	if config.httpClient != nil {
		copied := *config.httpClient
		httpClient = &copied
	}
	// Redirects are not followed: a redirected POST would be sent again as a
	// GET without its body, or to an address the caller did not choose.
	httpClient.CheckRedirect = func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }
	client.httpClient = httpClient
	return client, nil
}

func checkTimeout(timeout time.Duration) error {
	if timeout <= 0 {
		return invalidArgument("the timeout must be above 0.")
	}
	return nil
}

func checkRetries(maxRetries int) error {
	if maxRetries < 0 {
		return invalidArgument("the number of retries must be 0 or more.")
	}
	return nil
}

// RequestOption changes the settings of one call.
type RequestOption func(*requestConfig)

type requestConfig struct {
	timeout    *time.Duration
	maxRetries *int
	model      VoiceModel
}

// WithRequestTimeout sets how long each attempt of this call may take,
// instead of the client's timeout. To limit or cancel the call as a whole,
// use the context.
func WithRequestTimeout(timeout time.Duration) RequestOption {
	return func(c *requestConfig) { c.timeout = &timeout }
}

// WithRequestMaxRetries sets the number of retries of this call, instead of
// the client's.
func WithRequestMaxRetries(maxRetries int) RequestOption {
	return func(c *requestConfig) { c.maxRetries = &maxRetries }
}

// WithVoiceModel selects the model of GenderByVoice: VoiceModelV1 (the
// default), VoiceModelV2 or VoiceModelV3. Other calls ignore it.
func WithVoiceModel(model VoiceModel) RequestOption {
	return func(c *requestConfig) { c.model = model }
}

// Account --------------------------------------------------------------------

// Account checks your API key and returns the credits left
// (RemainingRequests). Uses no credits.
func (c *Client) Account(ctx context.Context, options ...RequestOption) (*AccountResult, error) {
	// The zero payload sends a GET without a body.
	return decode[AccountResult](c.sendWith(ctx, "/v1/account", payload{}, "application/json", configOf(options)))
}

// Names ----------------------------------------------------------------------

// GenderByName estimates the gender most often associated with a name.
// LastName is optional here (the other name calls need it). A name cannot
// tell a person's gender identity. Uses 1 credit.
func (c *Client) GenderByName(ctx context.Context, name Name, options ...RequestOption) (*GenderByNameResult, error) {
	return postName[GenderByNameResult](ctx, c, "/v1/voice-gender-recognition/api/name", name, false, options)
}

// AgeByName estimates the typical age associated with a first and last name:
// a rough statistical estimate, not a person's age. Uses 1 credit.
func (c *Client) AgeByName(ctx context.Context, name Name, options ...RequestOption) (*AgeByNameResult, error) {
	return postName[AgeByNameResult](ctx, c, "/v1/voice-gender-recognition/api/age", name, true, options)
}

// EthnicityByName estimates the ethnic-origin association of a name.
// Statistical only: never use it to classify or treat a person. Uses 1 credit.
func (c *Client) EthnicityByName(ctx context.Context, name Name, options ...RequestOption) (*EthnicityByNameResult, error) {
	return postName[EthnicityByNameResult](ctx, c, "/v1/voice-gender-recognition/api/ethnicity", name, true, options)
}

// LanguageByName estimates the language most associated with a first and last
// name. Uses 1 credit.
func (c *Client) LanguageByName(ctx context.Context, name Name, options ...RequestOption) (*LanguageByNameResult, error) {
	return postName[LanguageByNameResult](ctx, c, "/v1/voice-gender-recognition/api/language", name, true, options)
}

// Voice ----------------------------------------------------------------------

// GenderByVoice estimates the voice gender (female or male; v2 and v3 answer
// unknown when there is no clear speech) from a recording. Pick the model
// with WithVoiceModel: VoiceModelV1 (default), VoiceModelV2 whole-clip
// analysis, or VoiceModelV3 speaker-aware analysis for calls. Uses 5 credits;
// 10 with VoiceModelV3.
func (c *Client) GenderByVoice(ctx context.Context, file File, options ...RequestOption) (*GenderByVoiceResult, error) {
	path := "/v1/voice-gender-recognition/api"
	switch model := configOf(options).model; model {
	case "", VoiceModelV1:
	case VoiceModelV2, VoiceModelV3:
		path += "/" + string(model)
	default:
		return nil, invalidArgument("the model must be one of v1, v2, v3.")
	}
	return postFiles[GenderByVoiceResult](ctx, c, path, []part{{"file", file, kindAudio}}, options)
}

var audioURLPattern = regexp.MustCompile(`(?i)^https?://\S+$`)

// GenderByVoiceURL estimates the voice gender (v1 model) from a public
// http(s) audio URL. The API downloads the file itself: up to 10 MB, 3
// redirects and 20 seconds. The result has Gender but no Confidence. Uses 5
// credits.
func (c *Client) GenderByVoiceURL(ctx context.Context, audioURL string, options ...RequestOption) (*GenderByVoiceResult, error) {
	href := strings.TrimSpace(audioURL)
	if !audioURLPattern.MatchString(href) {
		return nil, invalidArgument("the URL must be an http or https URL.")
	}
	return postJSON[GenderByVoiceResult](ctx, c, "/v1/voice-gender-recognition/api/url", map[string]string{"url": href}, options)
}

// VoiceAge estimates the speaker's age in years from a recording, with
// female, male and child profile probabilities. Not an age verification.
// Uses 5 credits.
func (c *Client) VoiceAge(ctx context.Context, file File, options ...RequestOption) (*VoiceAgeResult, error) {
	return postFiles[VoiceAgeResult](ctx, c, "/v1/voice-age/api", []part{{"file", file, kindAudio}}, options)
}

// DeepfakeVoiceDetection estimates whether a recording is real or
// AI-generated or cloned, with probabilities. A signal, not proof. Uses 5
// credits.
func (c *Client) DeepfakeVoiceDetection(ctx context.Context, file File, options ...RequestOption) (*DeepfakeVoiceResult, error) {
	return postFiles[DeepfakeVoiceResult](ctx, c, "/v1/deep-voice-fake/api", []part{{"file", file, kindAudio}}, options)
}

// SpeechEmotion estimates the emotion expressed in a speech recording, with a
// score per emotion. Uses 5 credits.
func (c *Client) SpeechEmotion(ctx context.Context, file File, options ...RequestOption) (*SpeechEmotionResult, error) {
	return postFiles[SpeechEmotionResult](ctx, c, "/v1/speech-emotion/api", []part{{"file", file, kindAudio}}, options)
}

// AudioQuality measures the technical quality of a recording: speech, noise,
// loudness, clipping and an overall score. Uses 5 credits.
func (c *Client) AudioQuality(ctx context.Context, file File, options ...RequestOption) (*AudioQualityResult, error) {
	return postFiles[AudioQualityResult](ctx, c, "/v1/audio/quality/api", []part{{"file", file, kindAudio}}, options)
}

// SpeakerVerification estimates whether two recordings are the same speaker,
// with a similarity score. Uses 5 credits.
func (c *Client) SpeakerVerification(ctx context.Context, reference, candidate File, options ...RequestOption) (*SpeakerVerificationResult, error) {
	parts := []part{{"reference", reference, kindAudio}, {"candidate", candidate, kindAudio}}
	return postFiles[SpeakerVerificationResult](ctx, c, "/v1/speaker-verification/api", parts, options)
}

// Images ---------------------------------------------------------------------

// GenderByImage gives a male or female label with a score for each face or
// body in a photo (JPEG, PNG, WebP, BMP, GIF). Uses 5 credits.
func (c *Client) GenderByImage(ctx context.Context, file File, options ...RequestOption) (*GenderByImageResult, error) {
	return postFiles[GenderByImageResult](ctx, c, "/v1/image-gender/api", []part{{"file", file, kindImage}}, options)
}

// AgeByImage estimates the apparent age in years of each face or person in a
// photo. Not an age verification. Uses 5 credits.
func (c *Client) AgeByImage(ctx context.Context, file File, options ...RequestOption) (*AgeByImageResult, error) {
	return postFiles[AgeByImageResult](ctx, c, "/v1/image-gender/api/age", []part{{"file", file, kindImage}}, options)
}

// CSV ------------------------------------------------------------------------

// ValidateCSV checks a CSV of names (columns firstName/first_name and
// lastName/last_name) and returns its row count and headers. Uses 0 credits.
// It returns a *QuotaExceededError when the key has fewer credits left than
// the file has rows.
func (c *Client) ValidateCSV(ctx context.Context, file File, options ...RequestOption) (*CSVValidationResult, error) {
	return postFiles[CSVValidationResult](ctx, c, "/v1/voice-gender-recognition/api/csv/validate", []part{{"file", file, kindCSV}}, options)
}

const csvPath = "/v1/voice-gender-recognition/api/csv"

// ProcessCSV estimates gender, age, ethnicity and language for every row of a
// CSV of names. Uses 1 credit per row; a file with more rows than the key has
// credits left is refused.
//
// Rows are processed one after another, so a large file takes a while: keep
// files small enough to finish within the timeout. A retry would start the
// whole file again from the first row, so this method does not retry unless
// you pass WithRequestMaxRetries.
func (c *Client) ProcessCSV(ctx context.Context, file File, options ...RequestOption) (*CSVProcessResult, error) {
	return postFiles[CSVProcessResult](ctx, c, csvPath, []part{{"file", file, kindCSV}}, withoutRetries(options))
}

// ProcessCSVText is ProcessCSV with the result as CSV text: the input rows
// with the estimates added as columns. Uses 1 credit per row. Like ProcessCSV
// it does not retry unless you pass WithRequestMaxRetries.
func (c *Client) ProcessCSVText(ctx context.Context, file File, options ...RequestOption) (string, error) {
	config := configOf(withoutRetries(options))
	body, err := c.filesPayload([]part{{"file", file, kindCSV}}, [][2]string{{"responseFormat", "csv"}})
	if err != nil {
		return "", err
	}
	_, _, data, err := c.sendWith(ctx, csvPath, body, "text/csv, application/json", config)
	if err != nil {
		return "", err
	}
	return string(data), nil
}

// Helpers --------------------------------------------------------------------

type part struct {
	field string
	file  File
	kind  uploadKind
}

func configOf(options []RequestOption) requestConfig {
	var config requestConfig
	for _, option := range options {
		if option != nil {
			option(&config)
		}
	}
	return config
}

// withoutRetries makes 0 retries the default; a later option still wins.
func withoutRetries(options []RequestOption) []RequestOption {
	return append([]RequestOption{WithRequestMaxRetries(0)}, options...)
}

func (c *Client) filesPayload(parts []part, fields [][2]string) (payload, error) {
	uploads := make([]upload, 0, len(parts))
	for _, p := range parts {
		file, err := toUpload(p.file, p.kind, p.field)
		if err != nil {
			return payload{}, err
		}
		uploads = append(uploads, file)
	}
	return multipartPayload(uploads, fields)
}

func (c *Client) sendWith(ctx context.Context, path string, body payload, accept string, config requestConfig) (int, http.Header, []byte, error) {
	timeout, maxRetries := c.timeout, c.maxRetries
	if config.timeout != nil {
		if err := checkTimeout(*config.timeout); err != nil {
			return 0, nil, nil, err
		}
		timeout = *config.timeout
	}
	if config.maxRetries != nil {
		if err := checkRetries(*config.maxRetries); err != nil {
			return 0, nil, nil, err
		}
		maxRetries = *config.maxRetries
	}
	return c.send(ctx, path, body, accept, timeout, maxRetries)
}

func postName[T any](ctx context.Context, c *Client, path string, name Name, needsLastName bool, options []RequestOption) (*T, error) {
	firstName, lastName := strings.TrimSpace(name.FirstName), strings.TrimSpace(name.LastName)
	if firstName == "" {
		return nil, invalidArgument("FirstName is required.")
	}
	body := map[string]string{"firstName": firstName}
	if lastName != "" {
		body["lastName"] = lastName
	} else if needsLastName {
		return nil, invalidArgument("LastName is required: this call needs both names.")
	}
	return postJSON[T](ctx, c, path, body, options)
}

func postJSON[T any](ctx context.Context, c *Client, path string, value any, options []RequestOption) (*T, error) {
	config := configOf(options)
	// Check the settings before building the body, as for the file calls.
	if err := checkConfig(config); err != nil {
		return nil, err
	}
	body, err := jsonPayload(value)
	if err != nil {
		return nil, err
	}
	return decode[T](c.sendWith(ctx, path, body, "application/json", config))
}

func postFiles[T any](ctx context.Context, c *Client, path string, parts []part, options []RequestOption) (*T, error) {
	config := configOf(options)
	// Check the settings before reading any file.
	if err := checkConfig(config); err != nil {
		return nil, err
	}
	body, err := c.filesPayload(parts, nil)
	if err != nil {
		return nil, err
	}
	return decode[T](c.sendWith(ctx, path, body, "application/json", config))
}

func checkConfig(config requestConfig) error {
	if config.timeout != nil {
		if err := checkTimeout(*config.timeout); err != nil {
			return err
		}
	}
	if config.maxRetries != nil {
		return checkRetries(*config.maxRetries)
	}
	return nil
}

func decode[T any](status int, header http.Header, data []byte, err error) (*T, error) {
	if err != nil {
		return nil, err
	}
	result := new(T)
	if len(bytes.TrimSpace(data)) == 0 {
		return result, nil
	}
	if !json.Valid(data) {
		return nil, &APIError{StatusCode: status, Message: "The API returned a response that is not JSON.", Body: string(data), Header: header}
	}
	if err := json.Unmarshal(data, result); err != nil {
		return nil, &APIError{
			StatusCode: status,
			Message:    "The API returned JSON in a shape this SDK does not expect: " + err.Error(),
			Body:       parseLoose(data),
			Header:     header,
		}
	}
	if raw, ok := any(result).(interface{ setRaw([]byte) }); ok {
		raw.setRaw(data)
	}
	return result, nil
}
