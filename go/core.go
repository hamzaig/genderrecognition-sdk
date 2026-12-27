package genderrecognition

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math"
	"math/rand/v2"
	"mime/multipart"
	"net/http"
	"net/textproto"
	"strconv"
	"strings"
	"time"
)

const userAgent = "genderrecognition-go/" + Version

// Statuses that can pass by themselves. The API refunds the quota of a failed
// request, so a retry normally costs nothing extra; it is charged twice only
// when the first attempt finished on the server after the connection broke.
var retryStatuses = map[int]bool{408: true, 429: true, 500: true, 502: true, 503: true, 504: true}

type payload struct {
	contentType string
	data        []byte
}

func jsonPayload(value any) (payload, error) {
	data, err := json.Marshal(value)
	if err != nil {
		return payload{}, err
	}
	return payload{contentType: "application/json", data: data}, nil
}

var quoteEscaper = strings.NewReplacer(`\`, `\\`, `"`, `\"`, "\r", "", "\n", "")

func multipartPayload(uploads []upload, fields [][2]string) (payload, error) {
	var buffer bytes.Buffer
	writer := multipart.NewWriter(&buffer)
	for _, file := range uploads {
		header := textproto.MIMEHeader{}
		header.Set("Content-Disposition", fmt.Sprintf(`form-data; name="%s"; filename="%s"`,
			quoteEscaper.Replace(file.field), quoteEscaper.Replace(file.filename)))
		header.Set("Content-Type", file.contentType)
		part, err := writer.CreatePart(header)
		if err != nil {
			return payload{}, err
		}
		if _, err := part.Write(file.data); err != nil {
			return payload{}, err
		}
	}
	for _, field := range fields {
		if err := writer.WriteField(field[0], field[1]); err != nil {
			return payload{}, err
		}
	}
	if err := writer.Close(); err != nil {
		return payload{}, err
	}
	return payload{contentType: writer.FormDataContentType(), data: buffer.Bytes()}, nil
}

// send sends one API request, retrying where that can help, and returns the
// body of a successful response. It posts the payload; the zero payload sends a
// GET without a body.
func (c *Client) send(ctx context.Context, path string, body payload, accept string, timeout time.Duration, maxRetries int) (int, http.Header, []byte, error) {
	// Extra headers may replace Accept and User-Agent, but never the key or
	// the content type.
	header := http.Header{}
	header.Set("Accept", accept)
	header.Set("User-Agent", userAgent)
	for name, values := range c.header {
		header[http.CanonicalHeaderKey(name)] = append([]string(nil), values...)
	}
	header.Del("apiKey")
	header["apiKey"] = []string{c.apiKey} // written as-is, not as "Apikey"
	method := http.MethodPost
	if body.contentType == "" {
		method = http.MethodGet
		header.Del("Content-Type")
	} else {
		header.Set("Content-Type", body.contentType)
	}

	for attempt := 0; ; attempt++ {
		if err := ctx.Err(); err != nil {
			return 0, nil, nil, err
		}
		attemptCtx, cancel := context.WithTimeout(ctx, timeout)
		request, err := http.NewRequestWithContext(attemptCtx, method, c.baseURL+path, bytes.NewReader(body.data))
		if err != nil {
			cancel()
			return 0, nil, nil, err
		}
		request.Header = header.Clone()

		var data []byte
		response, err := c.httpClient.Do(request)
		if err == nil {
			data, err = io.ReadAll(response.Body)
			response.Body.Close()
		}
		timedOut := errors.Is(attemptCtx.Err(), context.DeadlineExceeded)
		cancel()

		if err != nil {
			if ctxErr := ctx.Err(); ctxErr != nil {
				return 0, nil, nil, ctxErr
			}
			if timedOut {
				return 0, nil, nil, &TimeoutError{&ConnectionError{
					Message: fmt.Sprintf("No response within %s.", timeout),
					Err:     context.DeadlineExceeded,
				}}
			}
			if attempt < maxRetries {
				if err := wait(ctx, c.backoff(attempt)); err != nil {
					return 0, nil, nil, err
				}
				continue
			}
			return 0, nil, nil, &ConnectionError{Message: fmt.Sprintf("Could not reach %s: %s", c.baseURL, err), Err: err}
		}

		status := response.StatusCode
		if status >= 200 && status < 300 {
			return status, response.Header, data, nil
		}
		if status >= 300 && status < 400 {
			location := response.Header.Get("Location")
			if location == "" {
				location = "another address"
			}
			return 0, nil, nil, &APIError{
				StatusCode: status,
				Message:    fmt.Sprintf("The API redirected to %s. Check the base URL.", location),
				Body:       string(data),
				Header:     response.Header,
			}
		}
		if attempt < maxRetries && retryStatuses[status] {
			if err := wait(ctx, c.retryDelay(response.Header, attempt)); err != nil {
				return 0, nil, nil, err
			}
			continue
		}
		return 0, nil, nil, errorFromResponse(status, parseLoose(data), response.Header)
	}
}

// parseLoose decodes JSON, or returns the raw text when it is not JSON.
func parseLoose(data []byte) any {
	var value any
	if err := json.Unmarshal(data, &value); err != nil {
		return string(data)
	}
	return value
}

func backoff(attempt int) time.Duration {
	base := math.Min(8000, 500*math.Pow(2, float64(attempt)))
	return time.Duration(base * (0.75 + rand.Float64()*0.5) * float64(time.Millisecond))
}

const maxRetryAfter = 60 * time.Second

func (c *Client) retryDelay(header http.Header, attempt int) time.Duration {
	if value := strings.TrimSpace(header.Get("Retry-After")); value != "" {
		delay := time.Duration(-1)
		if seconds, err := strconv.ParseFloat(value, 64); err == nil && !math.IsNaN(seconds) && !math.IsInf(seconds, 0) {
			if seconds >= 0 {
				delay = time.Duration(math.Min(seconds, maxRetryAfter.Seconds()) * float64(time.Second))
			}
		} else if when, err := http.ParseTime(value); err == nil {
			delay = time.Until(when)
		}
		if delay >= 0 {
			return min(delay, maxRetryAfter)
		}
	}
	return c.backoff(attempt)
}

func wait(ctx context.Context, delay time.Duration) error {
	timer := time.NewTimer(delay)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return ctx.Err()
	case <-timer.C:
		return nil
	}
}
