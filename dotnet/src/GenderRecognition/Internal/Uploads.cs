using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace GenderRecognition.Internal
{
    internal enum UploadKind
    {
        Audio,
        Image,
        Csv,
    }

    internal sealed class Upload
    {
        internal Upload(string field, string fileName, string contentType, byte[] data)
        {
            Field = field;
            FileName = fileName;
            ContentType = contentType;
            Data = data;
        }

        internal string Field { get; }

        internal string FileName { get; }

        internal string ContentType { get; }

        internal byte[] Data { get; }
    }

    /// <summary>Reads a <see cref="FileInput"/> into bytes with a name and content type the API accepts.</summary>
    internal static class Uploads
    {
        private static readonly Regex Extension = new Regex(@"\.([A-Za-z0-9]+)\z", RegexOptions.CultureInvariant);

        private static readonly Dictionary<string, string> TypeByExtension = new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["wav"] = "audio/wav", ["wave"] = "audio/wav", ["mp3"] = "audio/mpeg", ["m4a"] = "audio/mp4", ["mp4"] = "audio/mp4",
            ["aac"] = "audio/aac", ["flac"] = "audio/flac", ["ogg"] = "audio/ogg", ["oga"] = "audio/ogg", ["opus"] = "audio/opus",
            ["webm"] = "audio/webm", ["weba"] = "audio/webm", ["wma"] = "audio/x-ms-wma", ["amr"] = "audio/amr", ["3gp"] = "audio/3gpp",
            ["aif"] = "audio/aiff", ["aiff"] = "audio/aiff", ["au"] = "audio/basic", ["mka"] = "audio/x-matroska",
            ["jpg"] = "image/jpeg", ["jpeg"] = "image/jpeg", ["png"] = "image/png", ["webp"] = "image/webp", ["bmp"] = "image/bmp",
            ["gif"] = "image/gif", ["csv"] = "text/csv",
        };

        private static readonly Dictionary<string, string> ExtensionByType = new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["audio/wav"] = "wav", ["audio/wave"] = "wav", ["audio/x-wav"] = "wav", ["audio/mpeg"] = "mp3", ["audio/mp3"] = "mp3",
            ["audio/mp4"] = "m4a", ["audio/m4a"] = "m4a", ["audio/x-m4a"] = "m4a", ["audio/aac"] = "aac", ["audio/flac"] = "flac",
            ["audio/x-flac"] = "flac", ["audio/ogg"] = "ogg", ["audio/opus"] = "opus", ["audio/webm"] = "webm",
            ["audio/x-ms-wma"] = "wma", ["audio/amr"] = "amr", ["audio/3gpp"] = "3gp", ["audio/aiff"] = "aiff",
            ["audio/x-aiff"] = "aiff", ["audio/basic"] = "au", ["audio/x-matroska"] = "mka",
            ["image/jpeg"] = "jpg", ["image/png"] = "png", ["image/webp"] = "webp", ["image/bmp"] = "bmp", ["image/gif"] = "gif",
            ["text/csv"] = "csv",
        };

        // Extensions the API accepts. Most voice endpoints check the extension itself,
        // whatever the MIME type says, so the name sent must end in one of these.
        private static readonly HashSet<string> AudioExtensions = new HashSet<string>(StringComparer.Ordinal)
        {
            "wav", "mp3", "m4a", "flac", "ogg", "webm", "aac", "opus", "wma", "amr", "3gp", "aiff", "aif", "au", "wv", "ra",
            "ram", "ac3", "mka", "spx", "mid", "midi", "ape", "tta", "shn", "tak", "dsd", "dsf", "dff", "mp4",
        };

        private static readonly HashSet<string> ImageExtensions = new HashSet<string>(StringComparer.Ordinal)
        {
            "jpg", "jpeg", "png", "webp", "bmp", "gif",
        };

        private static readonly HashSet<string> CsvExtensions = new HashSet<string>(StringComparer.Ordinal) { "csv" };

        internal static async Task<Upload> ToUploadAsync(FileInput input, UploadKind kind, string field, CancellationToken cancellationToken)
        {
            if (input == null) throw new ArgumentNullException(field);
            string? fileName = input.FileName;
            byte[] bytes;
            if (input.Path != null)
            {
                string path = LocalPath(input.Path, field);
                bytes = await ReadFileAsync(path, cancellationToken).ConfigureAwait(false);
                fileName = fileName ?? BaseName(path);
            }
            else if (input.Bytes != null)
            {
                bytes = input.Bytes;
            }
            else
            {
                Stream stream = input.Stream!;
                if (!stream.CanRead) throw new ArgumentException(field + " stream can't be read.", field);
                // A FileStream knows its path: use the file's name, as for a path.
                if (fileName == null && stream is FileStream fileStream && !string.IsNullOrEmpty(fileStream.Name))
                {
                    fileName = BaseName(fileStream.Name);
                }
                bytes = await ReadAllAsync(stream, cancellationToken).ConfigureAwait(false);
            }

            string contentType = input.ContentType
                ?? TypeFromName(fileName)
                ?? (kind == UploadKind.Csv ? "text/csv" : Sniff(bytes, kind))
                ?? "application/octet-stream";
            string trimmed = fileName == null ? "" : fileName.Trim();
            string name = WithExtension(trimmed.Length > 0 ? trimmed : DefaultName(kind), contentType, kind);
            return new Upload(field, name, contentType, bytes);
        }

        private static string LocalPath(string source, string field)
        {
            if (source.IndexOf('\r') >= 0 || source.IndexOf('\n') >= 0)
            {
                throw new ArgumentException(
                    field + " looks like file contents, but a string is read as a file path. " +
                    "Pass the contents as bytes, for example FileInput.FromBytes(Encoding.UTF8.GetBytes(text)).",
                    field);
            }
            if (source.StartsWith("http://", StringComparison.OrdinalIgnoreCase) || source.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
            {
                throw new ArgumentException(
                    field + " is a web URL (" + source + "). Pass a local file path, a stream or bytes. " +
                    "For an audio link use GenderByVoiceUrlAsync(); for other files download them first, " +
                    "for example with HttpClient.GetByteArrayAsync(url).",
                    field);
            }
            if (source.StartsWith("file:", StringComparison.OrdinalIgnoreCase))
            {
                if (!Uri.TryCreate(source, UriKind.Absolute, out Uri? uri) || !uri.IsFile)
                {
                    throw new ArgumentException(field + " must be a local file path or a file: URL.", field);
                }
                return uri.LocalPath;
            }
            return source;
        }

        private static async Task<byte[]> ReadFileAsync(string path, CancellationToken cancellationToken)
        {
            using (var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 4096, useAsync: true))
            {
                return await ReadAllAsync(file, cancellationToken).ConfigureAwait(false);
            }
        }

        private static async Task<byte[]> ReadAllAsync(Stream stream, CancellationToken cancellationToken)
        {
            using (var buffer = new MemoryStream())
            {
                await stream.CopyToAsync(buffer, 81920, cancellationToken).ConfigureAwait(false);
                return buffer.ToArray();
            }
        }

        private static string BaseName(string path)
        {
            int cut = path.LastIndexOfAny(new[] { '/', '\\' });
            return cut < 0 ? path : path.Substring(cut + 1);
        }

        private static string DefaultName(UploadKind kind)
        {
            switch (kind)
            {
                case UploadKind.Audio: return "audio";
                case UploadKind.Image: return "image";
                default: return "names";
            }
        }

        private static HashSet<string> Allowed(UploadKind kind)
        {
            switch (kind)
            {
                case UploadKind.Audio: return AudioExtensions;
                case UploadKind.Image: return ImageExtensions;
                default: return CsvExtensions;
            }
        }

        private static string? ExtensionOf(string? name)
        {
            if (name == null) return null;
            Match match = Extension.Match(name);
            return match.Success ? match.Groups[1].Value.ToLowerInvariant() : null;
        }

        internal static string? TypeFromName(string? name)
        {
            string? extension = ExtensionOf(name);
            return extension != null && TypeByExtension.TryGetValue(extension, out string? type) ? type : null;
        }

        // A name that does not end in an extension the API accepts gets the one for
        // its type added: "voice" and "voice.wave" become "voice.wav" and "voice.wave.wav".
        internal static string WithExtension(string name, string type, UploadKind kind)
        {
            HashSet<string> allowed = Allowed(kind);
            string? current = ExtensionOf(name);
            if (current != null && allowed.Contains(current)) return name;
            if (!ExtensionByType.TryGetValue(type, out string? extension) && kind == UploadKind.Csv) extension = "csv";
            return extension != null && allowed.Contains(extension) ? name + "." + extension : name;
        }

        private static string Ascii(byte[] bytes, int start, int end)
        {
            if (end > bytes.Length) end = bytes.Length;
            var text = new StringBuilder();
            for (int i = start; i < end; i++) text.Append((char)bytes[i]);
            return text.ToString();
        }

        /// <summary>Recognises common audio and image formats from their first bytes.</summary>
        internal static string? Sniff(byte[] bytes, UploadKind kind)
        {
            if (bytes.Length < 4) return null;
            byte b0 = bytes[0], b1 = bytes[1], b2 = bytes[2], b3 = bytes[3];
            string tag = Ascii(bytes, 0, 4);
            if (tag == "RIFF")
            {
                string form = Ascii(bytes, 8, 12);
                if (form == "WAVE") return "audio/wav";
                if (form == "WEBP") return "image/webp";
                return null;
            }
            if (tag == "fLaC") return "audio/flac";
            if (tag == "OggS") return "audio/ogg";
            if (tag == "FORM" && Ascii(bytes, 8, 11) == "AIF") return "audio/aiff";
            if (Ascii(bytes, 0, 5) == "#!AMR") return "audio/amr";
            if (Ascii(bytes, 0, 3) == "ID3") return "audio/mpeg";
            if (b0 == 0x1a && b1 == 0x45 && b2 == 0xdf && b3 == 0xa3) return "audio/webm";
            if (b0 == 0x30 && b1 == 0x26 && b2 == 0xb2 && b3 == 0x75) return kind == UploadKind.Audio ? "audio/x-ms-wma" : null;
            if (Ascii(bytes, 4, 8) == "ftyp") return kind == UploadKind.Audio ? "audio/mp4" : null;
            if (b0 == 0xff && b1 == 0xd8 && b2 == 0xff) return "image/jpeg";
            if (b0 == 0x89 && Ascii(bytes, 1, 4) == "PNG") return "image/png";
            if (tag == "GIF8") return "image/gif";
            if (b0 == 0xff && (b1 & 0xf6) == 0xf0) return "audio/aac";
            if (b0 == 0xff && (b1 & 0xe0) == 0xe0 && (b1 & 0x06) != 0) return "audio/mpeg";
            if (kind == UploadKind.Image && b0 == 0x42 && b1 == 0x4d) return "image/bmp";
            return null;
        }
    }

    /// <summary>Writes a multipart/form-data body.</summary>
    internal static class Multipart
    {
        internal static byte[] Build(IReadOnlyList<Upload> uploads, IReadOnlyList<KeyValuePair<string, string>> fields, out string contentType)
        {
            string boundary = "----GenderRecognitionBoundary" + Guid.NewGuid().ToString("N");
            contentType = "multipart/form-data; boundary=" + boundary;
            using (var body = new MemoryStream())
            {
                foreach (Upload upload in uploads)
                {
                    Write(body, "--" + boundary + "\r\n");
                    Write(body, "Content-Disposition: form-data; name=\"" + Escape(upload.Field) + "\"; filename=\"" + Escape(upload.FileName) + "\"\r\n");
                    Write(body, "Content-Type: " + upload.ContentType.Replace("\r", "").Replace("\n", "") + "\r\n\r\n");
                    body.Write(upload.Data, 0, upload.Data.Length);
                    Write(body, "\r\n");
                }
                foreach (KeyValuePair<string, string> field in fields)
                {
                    Write(body, "--" + boundary + "\r\n");
                    Write(body, "Content-Disposition: form-data; name=\"" + Escape(field.Key) + "\"\r\n\r\n");
                    Write(body, field.Value + "\r\n");
                }
                Write(body, "--" + boundary + "--\r\n");
                return body.ToArray();
            }
        }

        // The same escaping browsers use for names in multipart/form-data.
        private static string Escape(string value)
        {
            return value.Replace("\r", "%0D").Replace("\n", "%0A").Replace("\"", "%22");
        }

        private static void Write(Stream stream, string text)
        {
            byte[] bytes = Encoding.UTF8.GetBytes(text);
            stream.Write(bytes, 0, bytes.Length);
        }
    }
}
