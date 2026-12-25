package genderrecognition

import "testing"

func TestSniffRecognisesFormatsFromTheFirstBytes(t *testing.T) {
	riff := func(form string) []byte { return append([]byte("RIFF\x00\x00\x00\x00"), form...) }
	cases := []struct {
		data []byte
		kind uploadKind
		want string
	}{
		{riff("WAVE"), kindAudio, "audio/wav"},
		{riff("WEBP"), kindImage, "image/webp"},
		{riff("AVI "), kindAudio, ""},
		{[]byte("fLaC\x00\x00"), kindAudio, "audio/flac"},
		{[]byte("OggS\x00\x02"), kindAudio, "audio/ogg"},
		{[]byte("FORM\x00\x00\x00\x00AIFF"), kindAudio, "audio/aiff"},
		{[]byte("#!AMR\n"), kindAudio, "audio/amr"},
		{[]byte("ID3\x04\x00"), kindAudio, "audio/mpeg"},
		{[]byte{0x1a, 0x45, 0xdf, 0xa3, 1}, kindAudio, "audio/webm"},
		{[]byte{0x30, 0x26, 0xb2, 0x75, 1}, kindAudio, "audio/x-ms-wma"},
		{[]byte{0x30, 0x26, 0xb2, 0x75, 1}, kindImage, ""},
		{[]byte("\x00\x00\x00\x20ftypM4A "), kindAudio, "audio/mp4"},
		{[]byte("\x00\x00\x00\x20ftypavif"), kindImage, ""},
		{jpegBytes, kindImage, "image/jpeg"},
		{pngBytes, kindImage, "image/png"},
		{[]byte("GIF89a"), kindImage, "image/gif"},
		{[]byte{0xff, 0xf1, 0x50, 0x80}, kindAudio, "audio/aac"},
		{[]byte{0xff, 0xfb, 0x90, 0x00}, kindAudio, "audio/mpeg"},
		{[]byte("BM\x00\x00\x00\x00"), kindImage, "image/bmp"},
		{[]byte("BM\x00\x00\x00\x00"), kindAudio, ""},
		{[]byte("abc"), kindAudio, ""},
		{[]byte("plain text here"), kindAudio, ""},
	}
	for _, c := range cases {
		if got := sniff(c.data, c.kind); got != c.want {
			t.Errorf("sniff(%q) = %q, want %q", c.data, got, c.want)
		}
	}
}

func TestTheNameSentAlwaysEndsInAnExtensionTheAPIAccepts(t *testing.T) {
	cases := []struct {
		file              File
		kind              uploadKind
		name, contentType string
	}{
		{FileFromBytes(wavBytes(), "voice"), kindAudio, "voice.wav", "audio/wav"},
		{FileFromBytes(wavBytes(), "voice.wave"), kindAudio, "voice.wave.wav", "audio/wav"},
		{FileFromBytes(wavBytes(), "VOICE.WAV"), kindAudio, "VOICE.WAV", "audio/wav"},
		{FileFromBytes(wavBytes(), "talk.oga"), kindAudio, "talk.oga.ogg", "audio/ogg"},
		{FileFromBytes(wavBytes(), "clip.mp4"), kindAudio, "clip.mp4", "audio/mp4"},
		{FileFromBytes(wavBytes(), `dir\sub/take.weba`), kindAudio, `dir\sub/take.weba.webm`, "audio/webm"},
		{FileFromBytes(wavBytes(), "  "), kindAudio, "audio.wav", "audio/wav"},
		{FileFromBytes([]byte("no known format"), ""), kindAudio, "audio", "application/octet-stream"},
		{FileFromBytes([]byte("no known format"), "song.xyz"), kindAudio, "song.xyz", "application/octet-stream"},
		{FileFromBytes(pngBytes, ""), kindImage, "image.png", "image/png"},
		{FileFromBytes(pngBytes, "photo.jpeg"), kindImage, "photo.jpeg", "image/jpeg"},
		{FileFromBytes(pngBytes, "scan.tiff"), kindImage, "scan.tiff.png", "image/png"},
		{FileFromBytes(wavBytes(), ""), kindImage, "image", "audio/wav"},
		{FileFromBytes(csvBytes, ""), kindCSV, "names.csv", "text/csv"},
		{FileFromBytes(csvBytes, "list.txt"), kindCSV, "list.txt.csv", "text/csv"},
		{FileFromBytes(csvBytes, "list.CSV"), kindCSV, "list.CSV", "text/csv"},
		{FileFromBytes(csvBytes, "list").WithContentType("application/vnd.ms-excel"), kindCSV, "list.csv", "application/vnd.ms-excel"},
		{FileFromBytes(wavBytes(), "").WithContentType("audio/x-wav"), kindAudio, "audio.wav", "audio/x-wav"},
	}
	for _, c := range cases {
		got, err := toUpload(c.file, c.kind, "file")
		if err != nil {
			t.Fatal(err)
		}
		if got.filename != c.name || got.contentType != c.contentType {
			t.Errorf("%q: sent %s (%s), want %s (%s)", c.file.filename, got.filename, got.contentType, c.name, c.contentType)
		}
	}
}

func TestBaseName(t *testing.T) {
	for path, want := range map[string]string{"a/b/c.wav": "c.wav", `C:\audio\c.wav`: "c.wav", "c.wav": "c.wav"} {
		if got := baseName(path); got != want {
			t.Errorf("baseName(%q) = %q, want %q", path, got, want)
		}
	}
}
