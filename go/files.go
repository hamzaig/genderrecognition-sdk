package genderrecognition

import (
	"io"
	"os"
	"regexp"
	"strings"
)

// File is a file to upload. Make one with FileFromPath, FileFromReader or
// FileFromBytes.
//
// The API checks each file's extension and type. The SDK takes them from the
// file name. When there is no usable name, it recognises common audio and
// image formats from the first bytes and adds the extension.
//
// Web URLs are not downloaded: use GenderByVoiceURL for audio links, or
// download the file yourself and pass its bytes.
type File struct {
	source      int
	path        string
	reader      io.Reader
	data        []byte
	filename    string
	contentType string
}

const (
	sourceNone = iota
	sourcePath
	sourceReader
	sourceBytes
)

// FileFromPath is a file on the local disk. Its base name is sent as the file
// name.
func FileFromPath(path string) File { return File{source: sourcePath, path: path} }

// FileFromReader is a file read from r until EOF. filename is the name with
// extension to send, for example "call.wav". When it is empty and r is an
// *os.File, the file's own name is used; otherwise the format is recognised
// from the first bytes.
func FileFromReader(r io.Reader, filename string) File {
	return File{source: sourceReader, reader: r, filename: filename}
}

// FileFromBytes is a file held in memory. filename is the name with extension
// to send, for example "call.wav". When it is empty, the format is recognised
// from the first bytes.
func FileFromBytes(data []byte, filename string) File {
	return File{source: sourceBytes, data: data, filename: filename}
}

// WithFilename returns a copy of the file that is sent under another name.
func (f File) WithFilename(filename string) File {
	f.filename = filename
	return f
}

// WithContentType returns a copy of the file with an explicit MIME type, for
// example "audio/wav". Without it the type is worked out from the name or the
// first bytes.
func (f File) WithContentType(contentType string) File {
	f.contentType = contentType
	return f
}

type uploadKind int

const (
	kindAudio uploadKind = iota
	kindImage
	kindCSV
)

type upload struct {
	field       string
	filename    string
	contentType string
	data        []byte
}

var typeByExtension = map[string]string{
	"wav": "audio/wav", "wave": "audio/wav", "mp3": "audio/mpeg", "m4a": "audio/mp4", "mp4": "audio/mp4",
	"aac": "audio/aac", "flac": "audio/flac", "ogg": "audio/ogg", "oga": "audio/ogg", "opus": "audio/opus",
	"webm": "audio/webm", "weba": "audio/webm", "wma": "audio/x-ms-wma", "amr": "audio/amr", "3gp": "audio/3gpp",
	"aif": "audio/aiff", "aiff": "audio/aiff", "au": "audio/basic", "mka": "audio/x-matroska",
	"jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png", "webp": "image/webp", "bmp": "image/bmp",
	"gif": "image/gif", "csv": "text/csv",
}

var extensionByType = map[string]string{
	"audio/wav": "wav", "audio/wave": "wav", "audio/x-wav": "wav", "audio/mpeg": "mp3", "audio/mp3": "mp3",
	"audio/mp4": "m4a", "audio/m4a": "m4a", "audio/x-m4a": "m4a", "audio/aac": "aac", "audio/flac": "flac",
	"audio/x-flac": "flac", "audio/ogg": "ogg", "audio/opus": "opus", "audio/webm": "webm",
	"audio/x-ms-wma": "wma", "audio/amr": "amr", "audio/3gpp": "3gp", "audio/aiff": "aiff",
	"audio/x-aiff": "aiff", "audio/basic": "au", "audio/x-matroska": "mka",
	"image/jpeg": "jpg", "image/png": "png", "image/webp": "webp", "image/bmp": "bmp", "image/gif": "gif",
	"text/csv": "csv",
}

var defaultName = map[uploadKind]string{kindAudio: "audio", kindImage: "image", kindCSV: "names"}

// Extensions the API accepts. Most voice endpoints check the extension itself,
// whatever the MIME type says, so the name sent must end in one of these.
var allowedExtensions = map[uploadKind]map[string]bool{
	kindAudio: set(
		"wav", "mp3", "m4a", "flac", "ogg", "webm", "aac", "opus", "wma", "amr", "3gp", "aiff", "aif", "au", "wv", "ra",
		"ram", "ac3", "mka", "spx", "mid", "midi", "ape", "tta", "shn", "tak", "dsd", "dsf", "dff", "mp4",
	),
	kindImage: set("jpg", "jpeg", "png", "webp", "bmp", "gif"),
	kindCSV:   set("csv"),
}

func set(values ...string) map[string]bool {
	out := make(map[string]bool, len(values))
	for _, value := range values {
		out[value] = true
	}
	return out
}

var (
	webURLPattern    = regexp.MustCompile(`(?i)^https?://`)
	extensionPattern = regexp.MustCompile(`(?i)\.([a-z0-9]+)$`)
)

// toUpload reads a File into memory with a name and content type the API accepts.
func toUpload(file File, kind uploadKind, field string) (upload, error) {
	filename := file.filename
	var data []byte
	switch file.source {
	case sourcePath:
		if strings.ContainsAny(file.path, "\r\n") {
			return upload{}, invalidArgument("%s looks like file contents, but FileFromPath takes a file path. Pass the contents with FileFromBytes.", field)
		}
		if webURLPattern.MatchString(file.path) {
			return upload{}, invalidArgument("%s is a web URL (%s). Pass a local file path, a reader or bytes. "+
				"For an audio link use GenderByVoiceURL; for other files download them first.", field, file.path)
		}
		if strings.TrimSpace(file.path) == "" {
			return upload{}, invalidArgument("%s has an empty file path.", field)
		}
		read, err := os.ReadFile(file.path)
		if err != nil {
			return upload{}, err
		}
		data = read
		if filename == "" {
			filename = baseName(file.path)
		}
	case sourceReader:
		if file.reader == nil {
			return upload{}, invalidArgument("%s has a nil reader.", field)
		}
		// An *os.File keeps its path: use the file's name, as for a path.
		if named, ok := file.reader.(interface{ Name() string }); ok && filename == "" {
			filename = baseName(named.Name())
		}
		read, err := io.ReadAll(file.reader)
		if err != nil {
			return upload{}, err
		}
		data = read
	case sourceBytes:
		data = file.data
	default:
		return upload{}, invalidArgument("%s must be a file: use FileFromPath, FileFromReader or FileFromBytes.", field)
	}

	contentType := strings.TrimSpace(file.contentType)
	if contentType == "" {
		contentType = typeFromName(filename)
	}
	if contentType == "" {
		if kind == kindCSV {
			contentType = "text/csv"
		} else {
			contentType = sniff(data, kind)
		}
	}
	if contentType == "" {
		contentType = "application/octet-stream"
	}
	name := strings.TrimSpace(filename)
	if name == "" {
		name = defaultName[kind]
	}
	return upload{field: field, filename: withExtension(name, contentType, kind), contentType: contentType, data: data}, nil
}

func baseName(path string) string {
	if index := strings.LastIndexAny(path, `/\`); index >= 0 {
		return path[index+1:]
	}
	return path
}

func extensionOf(name string) string {
	if match := extensionPattern.FindStringSubmatch(name); match != nil {
		return strings.ToLower(match[1])
	}
	return ""
}

func typeFromName(name string) string {
	return typeByExtension[extensionOf(name)]
}

// A name that does not end in an extension the API accepts gets the one for
// its type added: "voice" and "voice.wave" become "voice.wav" and "voice.wave.wav".
func withExtension(name, contentType string, kind uploadKind) string {
	if current := extensionOf(name); current != "" && allowedExtensions[kind][current] {
		return name
	}
	extension := extensionByType[contentType]
	if extension == "" && kind == kindCSV {
		extension = "csv"
	}
	if extension != "" && allowedExtensions[kind][extension] {
		return name + "." + extension
	}
	return name
}

func ascii(data []byte, start, end int) string {
	if start > len(data) {
		return ""
	}
	if end > len(data) {
		end = len(data)
	}
	return string(data[start:end])
}

// sniff recognises common audio and image formats from their first bytes.
func sniff(data []byte, kind uploadKind) string {
	if len(data) < 4 {
		return ""
	}
	b0, b1, b2, b3 := data[0], data[1], data[2], data[3]
	tag := ascii(data, 0, 4)
	switch {
	case tag == "RIFF":
		switch ascii(data, 8, 12) {
		case "WAVE":
			return "audio/wav"
		case "WEBP":
			return "image/webp"
		}
		return ""
	case tag == "fLaC":
		return "audio/flac"
	case tag == "OggS":
		return "audio/ogg"
	case tag == "FORM" && ascii(data, 8, 11) == "AIF":
		return "audio/aiff"
	case ascii(data, 0, 5) == "#!AMR":
		return "audio/amr"
	case ascii(data, 0, 3) == "ID3":
		return "audio/mpeg"
	case b0 == 0x1a && b1 == 0x45 && b2 == 0xdf && b3 == 0xa3:
		return "audio/webm"
	case b0 == 0x30 && b1 == 0x26 && b2 == 0xb2 && b3 == 0x75:
		if kind == kindAudio {
			return "audio/x-ms-wma"
		}
		return ""
	case ascii(data, 4, 8) == "ftyp":
		if kind == kindAudio {
			return "audio/mp4"
		}
		return ""
	case b0 == 0xff && b1 == 0xd8 && b2 == 0xff:
		return "image/jpeg"
	case b0 == 0x89 && ascii(data, 1, 4) == "PNG":
		return "image/png"
	case tag == "GIF8":
		return "image/gif"
	case b0 == 0xff && b1&0xf6 == 0xf0:
		return "audio/aac"
	case b0 == 0xff && b1&0xe0 == 0xe0 && b1&0x06 != 0:
		return "audio/mpeg"
	case kind == kindImage && b0 == 0x42 && b1 == 0x4d:
		return "image/bmp"
	}
	return ""
}
