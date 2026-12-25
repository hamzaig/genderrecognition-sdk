using System.Collections.Concurrent;
using System.Collections.Specialized;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;

namespace GenderRecognition.Tests;

/// <summary>One request the local server received, exactly as it arrived.</summary>
public sealed record Recorded(string Method, string Path, NameValueCollection Headers, IReadOnlyList<string> HeaderLines, byte[] Body)
{
    public string Text => Encoding.UTF8.GetString(Body);

    public JsonElement Json => JsonDocument.Parse(Body).RootElement.Clone();

    public string? Header(string name) => Headers[name];
}

/// <summary>What the local server answers. <c>Drop</c> closes the connection without an answer.</summary>
public sealed record Reply(int Status = 200, string? Json = null, string? Text = null, Dictionary<string, string>? Headers = null, int DelayMs = 0, bool Drop = false);

/// <summary>
/// A local stand-in for the API: a small HTTP/1.1 server on a 127.0.0.1 socket, so the
/// tests see the exact bytes the client puts on the wire. The handler gets each request
/// and its number. One request per connection.
/// </summary>
public sealed class MockApi : IDisposable
{
    private readonly TcpListener _listener;
    private readonly Func<Recorded, int, Reply> _handler;
    private readonly ConcurrentQueue<Recorded> _requests = new();
    private readonly CancellationTokenSource _closing = new();
    private int _count;

    public MockApi(Func<Recorded, int, Reply>? handler = null)
    {
        _handler = handler ?? ((_, _) => new Reply(Json: "{\"success\":true}"));
        _listener = new TcpListener(IPAddress.Loopback, 0);
        _listener.Start();
        BaseUrl = $"http://127.0.0.1:{((IPEndPoint)_listener.LocalEndpoint).Port}";
        _ = Task.Run(AcceptAsync);
    }

    public string BaseUrl { get; }

    public IReadOnlyList<Recorded> Requests => _requests.ToArray();

    public GenderRecognitionClient Client(Action<GenderRecognitionClientOptions>? configure = null)
    {
        var options = new GenderRecognitionClientOptions { ApiKey = "test-key", BaseUrl = BaseUrl };
        configure?.Invoke(options);
        return new GenderRecognitionClient(options);
    }

    public void Dispose()
    {
        _closing.Cancel();
        _listener.Stop();
    }

    private async Task AcceptAsync()
    {
        while (!_closing.IsCancellationRequested)
        {
            TcpClient connection;
            try
            {
                connection = await _listener.AcceptTcpClientAsync(_closing.Token);
            }
            catch (Exception)
            {
                return;
            }
            _ = Task.Run(() => HandleAsync(connection));
        }
    }

    private async Task HandleAsync(TcpClient connection)
    {
        try
        {
            using (connection)
            {
                NetworkStream stream = connection.GetStream();
                Recorded? record = await ReadRequestAsync(stream);
                if (record == null) return;
                _requests.Enqueue(record);
                Reply reply = _handler(record, Interlocked.Increment(ref _count));
                if (reply.DelayMs > 0) await Task.Delay(reply.DelayMs, _closing.Token);
                if (reply.Drop)
                {
                    connection.LingerState = new LingerOption(true, 0); // reset, no answer
                    return;
                }
                byte[] payload = Encoding.UTF8.GetBytes(reply.Json ?? reply.Text ?? "");
                var head = new StringBuilder();
                head.Append("HTTP/1.1 ").Append(reply.Status).Append(" Status\r\n");
                var headers = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase)
                {
                    ["Content-Type"] = reply.Json != null ? "application/json" : "text/plain",
                };
                foreach (var header in reply.Headers ?? new()) headers[header.Key] = header.Value;
                foreach (var header in headers) head.Append(header.Key).Append(": ").Append(header.Value).Append("\r\n");
                // 204 and 304 answers have no body, so no length either.
                if (reply.Status != 204 && reply.Status != 304) head.Append("Content-Length: ").Append(payload.Length).Append("\r\n");
                head.Append("Connection: close\r\n\r\n");
                await stream.WriteAsync(Encoding.ASCII.GetBytes(head.ToString()));
                if (reply.Status != 204 && reply.Status != 304) await stream.WriteAsync(payload);
                await stream.FlushAsync();
                connection.Client.Shutdown(SocketShutdown.Send);
            }
        }
        catch (Exception)
        {
            // The client went away (a timeout or a cancelled call), or the server is closing.
        }
    }

    private async Task<Recorded?> ReadRequestAsync(NetworkStream stream)
    {
        var received = new MemoryStream();
        var buffer = new byte[16384];
        int headEnd = -1;
        while (headEnd < 0)
        {
            int read = await stream.ReadAsync(buffer, _closing.Token);
            if (read == 0) return null;
            received.Write(buffer, 0, read);
            headEnd = received.GetBuffer().AsSpan(0, (int)received.Length).IndexOf("\r\n\r\n"u8);
        }
        string[] lines = Encoding.Latin1.GetString(received.GetBuffer(), 0, headEnd).Split("\r\n");
        string[] requestLine = lines[0].Split(' ');
        var headers = new NameValueCollection(StringComparer.OrdinalIgnoreCase);
        foreach (string line in lines.Skip(1))
        {
            int colon = line.IndexOf(':');
            headers.Add(line.Substring(0, colon), line.Substring(colon + 1).Trim());
        }
        Assert.Null(headers["Transfer-Encoding"]); // the client always sends a length
        int length = int.Parse(headers["Content-Length"] ?? "0");
        int bodyStart = headEnd + 4;
        while (received.Length - bodyStart < length)
        {
            int read = await stream.ReadAsync(buffer, _closing.Token);
            if (read == 0) return null;
            received.Write(buffer, 0, read);
        }
        byte[] body = received.GetBuffer().AsSpan(bodyStart, length).ToArray();
        return new Recorded(requestLine[0], requestLine[1], headers, lines.Skip(1).ToArray(), body);
    }
}

/// <summary>One part of a multipart/form-data body.</summary>
public sealed record FormPart(string Name, string? FileName, string? ContentType, byte[] Data)
{
    public string Text => Encoding.UTF8.GetString(Data);
}

/// <summary>Reads the multipart body the client sent, from its raw bytes.</summary>
public static class Form
{
    public static List<FormPart> Parse(Recorded request)
    {
        string contentType = request.Header("Content-Type") ?? "";
        Assert.StartsWith("multipart/form-data; boundary=", contentType);
        string boundary = contentType.Substring("multipart/form-data; boundary=".Length).Trim('"');
        byte[] delimiter = Encoding.ASCII.GetBytes("--" + boundary);
        byte[] body = request.Body;
        var parts = new List<FormPart>();

        int position = IndexOf(body, delimiter, 0);
        Assert.Equal(0, position);
        while (true)
        {
            position += delimiter.Length;
            if (body[position] == '-' && body[position + 1] == '-')
            {
                Assert.Equal(body.Length, position + 4); // "--\r\n" ends the body
                break;
            }
            Assert.Equal((byte)'\r', body[position]);
            Assert.Equal((byte)'\n', body[position + 1]);
            position += 2;
            int headerEnd = IndexOf(body, "\r\n\r\n"u8.ToArray(), position);
            Assert.True(headerEnd > 0, "part headers end with a blank line");
            string[] headerLines = Encoding.UTF8.GetString(body, position, headerEnd - position).Split("\r\n");
            int dataStart = headerEnd + 4;
            int next = IndexOf(body, Encoding.ASCII.GetBytes("\r\n--" + boundary), dataStart);
            Assert.True(next >= 0, "every part is closed by the boundary");
            byte[] data = body[dataStart..next];

            string? name = null, fileName = null, type = null;
            foreach (string line in headerLines)
            {
                if (line.StartsWith("Content-Disposition:", StringComparison.OrdinalIgnoreCase))
                {
                    Assert.Contains("form-data;", line);
                    name = Quoted(line, " name=");
                    fileName = Quoted(line, " filename=");
                }
                else if (line.StartsWith("Content-Type:", StringComparison.OrdinalIgnoreCase))
                {
                    type = line.Substring("Content-Type:".Length).Trim();
                }
            }
            Assert.NotNull(name);
            parts.Add(new FormPart(name!, fileName, type, data));
            position = next + 2;
        }
        return parts;
    }

    private static string? Quoted(string line, string key)
    {
        int start = line.IndexOf(key + "\"", StringComparison.Ordinal);
        if (start < 0) return null;
        start += key.Length + 1;
        int end = line.IndexOf('"', start);
        return line.Substring(start, end - start);
    }

    private static int IndexOf(byte[] haystack, byte[] needle, int from)
    {
        return haystack.AsSpan(from).IndexOf(needle) is int found and >= 0 ? found + from : -1;
    }
}

/// <summary>Small valid file headers for the tests.</summary>
public static class Samples
{
    public static readonly byte[] Png = Convert.FromHexString("89504e470d0a1a0a0000000d49484452");
    public static readonly byte[] Jpeg = Convert.FromHexString("ffd8ffe000104a46494600010100");

    /// <summary>A valid 16 kHz mono WAV file with a few silent samples.</summary>
    public static byte[] Wav()
    {
        var bytes = new byte[52];
        using var writer = new BinaryWriter(new MemoryStream(bytes));
        writer.Write(Encoding.ASCII.GetBytes("RIFF"));
        writer.Write((uint)44);
        writer.Write(Encoding.ASCII.GetBytes("WAVE"));
        writer.Write(Encoding.ASCII.GetBytes("fmt "));
        writer.Write((uint)16);
        writer.Write((ushort)1);
        writer.Write((ushort)1);
        writer.Write((uint)16000);
        writer.Write((uint)32000);
        writer.Write((ushort)2);
        writer.Write((ushort)16);
        writer.Write(Encoding.ASCII.GetBytes("data"));
        writer.Write((uint)8);
        return bytes;
    }
}
