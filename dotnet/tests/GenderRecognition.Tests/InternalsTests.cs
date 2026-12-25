using System.Text;
using GenderRecognition.Internal;

namespace GenderRecognition.Tests;

public class InternalsTests
{
    private static byte[] Hex(string hex) => Convert.FromHexString(hex);

    private static byte[] Ascii(string text) => Encoding.ASCII.GetBytes(text);

    [Fact]
    public void File_types_are_recognised_from_their_first_bytes()
    {
        Assert.Equal("audio/wav", Uploads.Sniff(Samples.Wav(), UploadKind.Audio));
        Assert.Equal("image/webp", Uploads.Sniff(Ascii("RIFF\0\0\0\0WEBPVP8 "), UploadKind.Image));
        Assert.Null(Uploads.Sniff(Ascii("RIFF\0\0\0\0AVI LIST"), UploadKind.Audio));
        Assert.Equal("audio/flac", Uploads.Sniff(Ascii("fLaC\0\0"), UploadKind.Audio));
        Assert.Equal("audio/ogg", Uploads.Sniff(Ascii("OggS\0\0"), UploadKind.Audio));
        Assert.Equal("audio/aiff", Uploads.Sniff(Ascii("FORM\0\0\0\0AIFFCOMM"), UploadKind.Audio));
        Assert.Equal("audio/amr", Uploads.Sniff(Ascii("#!AMR\n"), UploadKind.Audio));
        Assert.Equal("audio/mpeg", Uploads.Sniff(Ascii("ID3\u0004\0\0"), UploadKind.Audio));
        Assert.Equal("audio/mpeg", Uploads.Sniff(Hex("fffb9064"), UploadKind.Audio));
        Assert.Equal("audio/aac", Uploads.Sniff(Hex("fff15080"), UploadKind.Audio));
        Assert.Equal("audio/webm", Uploads.Sniff(Hex("1a45dfa3"), UploadKind.Audio));
        Assert.Equal("audio/x-ms-wma", Uploads.Sniff(Hex("3026b275"), UploadKind.Audio));
        Assert.Null(Uploads.Sniff(Hex("3026b275"), UploadKind.Image));
        Assert.Equal("audio/mp4", Uploads.Sniff(Hex("00000020667479704d344120"), UploadKind.Audio));
        Assert.Null(Uploads.Sniff(Hex("00000020667479704d344120"), UploadKind.Image));
        Assert.Equal("image/jpeg", Uploads.Sniff(Samples.Jpeg, UploadKind.Image));
        Assert.Equal("image/png", Uploads.Sniff(Samples.Png, UploadKind.Image));
        Assert.Equal("image/gif", Uploads.Sniff(Ascii("GIF89a"), UploadKind.Image));
        Assert.Equal("image/bmp", Uploads.Sniff(Ascii("BM\0\0\0\0"), UploadKind.Image));
        Assert.Null(Uploads.Sniff(Ascii("BM\0\0\0\0"), UploadKind.Audio));
        Assert.Null(Uploads.Sniff(new byte[] { 1, 2, 3 }, UploadKind.Audio));
        Assert.Null(Uploads.Sniff(new byte[] { 1, 2, 3, 4, 5 }, UploadKind.Audio));
    }

    [Theory]
    [InlineData("a.wav", "audio/wav")]
    [InlineData("a.WAVE", "audio/wav")]
    [InlineData("a.mp3", "audio/mpeg")]
    [InlineData("a.m4a", "audio/mp4")]
    [InlineData("a.mp4", "audio/mp4")]
    [InlineData("a.aac", "audio/aac")]
    [InlineData("a.flac", "audio/flac")]
    [InlineData("a.ogg", "audio/ogg")]
    [InlineData("a.oga", "audio/ogg")]
    [InlineData("a.opus", "audio/opus")]
    [InlineData("a.webm", "audio/webm")]
    [InlineData("a.weba", "audio/webm")]
    [InlineData("a.wma", "audio/x-ms-wma")]
    [InlineData("a.amr", "audio/amr")]
    [InlineData("a.3gp", "audio/3gpp")]
    [InlineData("a.aif", "audio/aiff")]
    [InlineData("a.aiff", "audio/aiff")]
    [InlineData("a.au", "audio/basic")]
    [InlineData("a.mka", "audio/x-matroska")]
    [InlineData("a.jpg", "image/jpeg")]
    [InlineData("a.jpeg", "image/jpeg")]
    [InlineData("a.png", "image/png")]
    [InlineData("a.webp", "image/webp")]
    [InlineData("a.bmp", "image/bmp")]
    [InlineData("a.gif", "image/gif")]
    [InlineData("a.csv", "text/csv")]
    [InlineData("a.txt", null)]
    [InlineData("noextension", null)]
    public void Content_types_come_from_the_extension(string name, string? expected)
    {
        Assert.Equal(expected, Uploads.TypeFromName(name));
    }

    [Fact]
    public void Retry_after_is_seconds_or_a_date_capped_at_a_minute()
    {
        DateTimeOffset now = new(2026, 12, 25, 10, 0, 0, TimeSpan.Zero);
        Assert.Equal(TimeSpan.Zero, Transport.RetryDelay("0", 0, now));
        Assert.Equal(TimeSpan.FromSeconds(7), Transport.RetryDelay("7", 0, now));
        Assert.Equal(TimeSpan.FromMilliseconds(1500), Transport.RetryDelay(" 1.5 ", 0, now));
        Assert.Equal(TimeSpan.FromSeconds(60), Transport.RetryDelay("3600", 0, now));
        Assert.Equal(TimeSpan.FromSeconds(20), Transport.RetryDelay("Fri, 25 Dec 2026 10:00:20 GMT", 0, now));
        Assert.Equal(TimeSpan.FromSeconds(60), Transport.RetryDelay("Fri, 25 Dec 2026 11:00:00 GMT", 0, now));

        // No header, a negative number, a date in the past or nonsense: the backoff.
        foreach (string? value in new[] { null, "", "-5", "Fri, 25 Dec 2026 09:00:00 GMT", "soon" })
        {
            for (int attempt = 0; attempt < 8; attempt++)
            {
                double basis = Math.Min(8000, 500 * Math.Pow(2, attempt));
                double delay = Transport.RetryDelay(value, attempt, now).TotalMilliseconds;
                Assert.InRange(delay, basis * 0.75, basis * 1.25);
            }
        }
    }

    [Fact]
    public void The_backoff_doubles_up_to_eight_seconds_with_jitter()
    {
        for (int i = 0; i < 200; i++)
        {
            Assert.InRange(Transport.Backoff(0).TotalMilliseconds, 375, 625);
            Assert.InRange(Transport.Backoff(1).TotalMilliseconds, 750, 1250);
            Assert.InRange(Transport.Backoff(4).TotalMilliseconds, 6000, 10000);
            Assert.InRange(Transport.Backoff(10).TotalMilliseconds, 6000, 10000);
        }
    }
}
