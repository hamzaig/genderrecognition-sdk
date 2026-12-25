using System;
using System.IO;

namespace GenderRecognition
{
    /// <summary>
    /// A file to upload: a local path, bytes or a stream, with an optional file name and
    /// content type. A <see cref="string"/> converts to a <see cref="FileInput"/> as a local path.
    /// Web URLs are not downloaded: use <see cref="GenderRecognitionClient.GenderByVoiceUrlAsync(string, RequestOptions, System.Threading.CancellationToken)"/>
    /// for audio links, or download the file yourself.
    /// </summary>
    public sealed class FileInput
    {
        private FileInput(string? path, byte[]? bytes, Stream? stream, string? fileName, string? contentType)
        {
            Path = path;
            Bytes = bytes;
            Stream = stream;
            FileName = fileName;
            ContentType = contentType;
        }

        internal string? Path { get; }

        internal byte[]? Bytes { get; }

        internal Stream? Stream { get; }

        /// <summary>File name with extension to send, for example <c>call.wav</c>. The API checks the type by MIME type or extension.</summary>
        public string? FileName { get; }

        /// <summary>MIME type, for example <c>audio/wav</c>. Worked out from the name or the bytes when left out.</summary>
        public string? ContentType { get; }

        /// <summary>A local file, by path or <c>file:</c> URL.</summary>
        /// <param name="path">Path of the file to read.</param>
        /// <param name="fileName">File name to send instead of the path's own name.</param>
        /// <param name="contentType">MIME type to send instead of the one worked out from the name.</param>
        public static FileInput FromPath(string path, string? fileName = null, string? contentType = null)
        {
            if (path == null) throw new ArgumentNullException(nameof(path));
            return new FileInput(path, null, null, fileName, contentType);
        }

        /// <summary>The bytes of a file. Don't change the array until the call has finished.</summary>
        /// <param name="bytes">The file's contents.</param>
        /// <param name="fileName">File name with extension, for example <c>call.wav</c>. When left out, the type is recognised from the first bytes.</param>
        /// <param name="contentType">MIME type to send instead of the one worked out from the name or the bytes.</param>
        public static FileInput FromBytes(byte[] bytes, string? fileName = null, string? contentType = null)
        {
            if (bytes == null) throw new ArgumentNullException(nameof(bytes));
            return new FileInput(null, bytes, null, fileName, contentType);
        }

        /// <summary>
        /// A readable stream. It is read from its current position to its end before the
        /// request is sent, and it is not closed. A <see cref="FileStream"/> without a
        /// <paramref name="fileName"/> uses the name of its file.
        /// </summary>
        /// <param name="stream">The stream to read.</param>
        /// <param name="fileName">File name with extension, for example <c>call.wav</c>. When left out, the type is recognised from the first bytes.</param>
        /// <param name="contentType">MIME type to send instead of the one worked out from the name or the bytes.</param>
        public static FileInput FromStream(Stream stream, string? fileName = null, string? contentType = null)
        {
            if (stream == null) throw new ArgumentNullException(nameof(stream));
            return new FileInput(null, null, stream, fileName, contentType);
        }

        /// <summary>Reads a string as a local file path, the same as <see cref="FromPath(string, string, string)"/>.</summary>
        /// <param name="path">Path of the file to read.</param>
        public static implicit operator FileInput(string path)
        {
            return FromPath(path);
        }
    }
}
