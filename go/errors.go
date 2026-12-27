package genderrecognition

import (
	"errors"
	"fmt"
	"net/http"
	"regexp"
	"strings"
)

// ErrMissingAPIKey is returned by NewClient when no API key was given and the
// GENDERRECOGNITION_API_KEY environment variable is empty. Test for it with
// errors.Is.
var ErrMissingAPIKey = errors.New("genderrecognition: missing API key")

// ErrInvalidArgument is wrapped by the errors returned for wrong arguments,
// such as a missing first name or an unknown model. They are returned before
// any request is sent. Test for it with errors.Is.
var ErrInvalidArgument = errors.New("genderrecognition: invalid argument")

func invalidArgument(format string, args ...any) error {
	return fmt.Errorf("%w: %s", ErrInvalidArgument, fmt.Sprintf(format, args...))
}

// APIError is returned when the API answers with an HTTP error status. The
// more specific errors (BadRequestError, AuthenticationError and so on) all
// unwrap to an *APIError, so errors.As with an *APIError target matches any
// of them.
type APIError struct {
	// StatusCode is the HTTP status code.
	StatusCode int
	// Message is the API's error message.
	Message string
	// Code is the machine-readable code when the API sends one, for example
	// "RATE_LIMIT_EXCEEDED".
	Code string
	// DetailedMessage is the extra explanation when the API sends one, for
	// example the required and available requests.
	DetailedMessage string
	// Details holds structured details when the API sends them, for example
	// limit, used and reset_date.
	Details map[string]any
	// SuggestedAction is what the API suggests doing next, when it says.
	SuggestedAction string
	// Body is the response body: the decoded JSON value, or the raw text as a
	// string when it is not JSON.
	Body any
	// Header holds the response headers.
	Header http.Header
}

func (e *APIError) Error() string {
	return fmt.Sprintf("genderrecognition: %s (HTTP %d)", e.Message, e.StatusCode)
}

// BadRequestError is HTTP 400 and other 4xx: the request was not valid (a
// missing name, an unsupported file type and so on).
type BadRequestError struct{ *APIError }

// AuthenticationError is HTTP 401: no API key or an invalid key. An older 404 "Invalid API key" answer is treated the same.
type AuthenticationError struct{ *APIError }

// QuotaExceededError means the key has too little quota left (HTTP 402, or
// 400 with the code RATE_LIMIT_EXCEEDED).
type QuotaExceededError struct{ *APIError }

// NotFoundError is HTTP 404: usually a
// wrong base URL.
type NotFoundError struct{ *APIError }

// RateLimitError is HTTP 429: too many requests in a short time.
type RateLimitError struct{ *APIError }

// InternalServerError is HTTP 5xx: the API could not process the request.
type InternalServerError struct{ *APIError }

// Unwrap returns the underlying *APIError.
func (e *BadRequestError) Unwrap() error { return e.APIError }

// Unwrap returns the underlying *APIError.
func (e *AuthenticationError) Unwrap() error { return e.APIError }

// Unwrap returns the underlying *APIError.
func (e *QuotaExceededError) Unwrap() error { return e.APIError }

// Unwrap returns the underlying *APIError.
func (e *NotFoundError) Unwrap() error { return e.APIError }

// Unwrap returns the underlying *APIError.
func (e *RateLimitError) Unwrap() error { return e.APIError }

// Unwrap returns the underlying *APIError.
func (e *InternalServerError) Unwrap() error { return e.APIError }

// ConnectionError means the API could not be reached (DNS, a refused or reset
// connection). Unwrap gives the underlying error.
type ConnectionError struct {
	Message string
	Err     error
}

func (e *ConnectionError) Error() string { return "genderrecognition: " + e.Message }

// Unwrap returns the underlying error.
func (e *ConnectionError) Unwrap() error { return e.Err }

// TimeoutError means there was no complete answer within the timeout. It
// unwraps to a *ConnectionError, and through it to context.DeadlineExceeded.
type TimeoutError struct{ *ConnectionError }

// Unwrap returns the underlying *ConnectionError.
func (e *TimeoutError) Unwrap() error { return e.ConnectionError }

// Timeout reports true, as for a net.Error.
func (e *TimeoutError) Timeout() bool { return true }

var (
	invalidKeyPattern = regexp.MustCompile(`(?i)invalid api key`)
	quotaPattern      = regexp.MustCompile(`(?i)insufficient remaining requests`)
)

// errorFromResponse picks the error type and message for an HTTP error response.
func errorFromResponse(status int, body any, header http.Header) error {
	e := describeError(status, body)
	e.Body = body
	e.Header = header
	switch {
	case status == 401 || (status == 404 && invalidKeyPattern.MatchString(e.Message)):
		return &AuthenticationError{e}
	case status == 402 || e.Code == "RATE_LIMIT_EXCEEDED" || quotaPattern.MatchString(e.Message):
		return &QuotaExceededError{e}
	case status == 429:
		return &RateLimitError{e}
	case status == 404:
		return &NotFoundError{e}
	case status >= 500:
		return &InternalServerError{e}
	case status >= 400:
		return &BadRequestError{e}
	}
	return e
}

// The API sends either { "error": "text", "code": "…" } (the code is not always
// there) or
// { "error": { code, message, detailedMessage, details, suggested_action } }.
func describeError(status int, body any) *APIError {
	e := &APIError{StatusCode: status, Message: fmt.Sprintf("Request failed with HTTP %d", status)}
	switch value := body.(type) {
	case map[string]any:
		if text, ok := value["error"].(string); ok && strings.TrimSpace(text) != "" {
			e.Message = text
		} else if detail, ok := value["error"].(map[string]any); ok {
			code, hasCode := detail["code"].(string)
			if message, ok := detail["message"].(string); ok && message != "" {
				e.Message = message
			} else if hasCode && code != "" {
				e.Message = code
			}
			e.Code = code
			e.DetailedMessage, _ = detail["detailedMessage"].(string)
			e.Details, _ = detail["details"].(map[string]any)
			e.SuggestedAction, _ = detail["suggested_action"].(string)
		} else if text, ok := value["message"].(string); ok && strings.TrimSpace(text) != "" {
			e.Message = text
		}
		if e.Code == "" {
			e.Code, _ = value["code"].(string)
		}
	case string:
		text := strings.TrimSpace(value)
		if text != "" && len(text) <= 300 && !strings.HasPrefix(text, "<") {
			e.Message = e.Message + ": " + text
		}
	}
	return e
}
