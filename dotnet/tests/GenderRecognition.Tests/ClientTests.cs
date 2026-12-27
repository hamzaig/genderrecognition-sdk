using System.Diagnostics;
using System.Reflection;
using System.Text;
using System.Text.Json;

namespace GenderRecognition.Tests;

public class ClientTests
{
    private const string NameOk = "{\"success\":true,\"name\":\"Alex Valen\",\"gender\":\"Unisex\",\"confidence\":85,\"remainingRequests\":2999}";

    private const string Quota =
        "{\"success\":false,\"error\":{\"code\":\"RATE_LIMIT_EXCEEDED\",\"message\":\"API rate limit exceeded\"," +
        "\"detailedMessage\":\"Required: 5, available: 0\",\"details\":{\"limit\":300,\"used\":300,\"reset_date\":\"2027-01-01\"}," +
        "\"suggested_action\":\"Upgrade your plan\"}}";

    private static Func<Recorded, int, Reply> Always(string json) => (_, _) => new Reply(Json: json);

    [Fact]
    public void Version_matches_the_assembly_and_the_user_agent()
    {
        Assert.Equal("1.1.0", GenderRecognitionClient.Version);
        string? built = typeof(GenderRecognitionClient).Assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion;
        Assert.Equal(GenderRecognitionClient.Version, built);
        Assert.Equal("https://api.genderrecognition.com", GenderRecognitionClient.DefaultBaseUrl);
        Assert.Equal("GENDERRECOGNITION_API_KEY", GenderRecognitionClient.ApiKeyEnvironmentVariable);
    }

    [Fact]
    public async Task The_client_needs_an_api_key_from_options_or_the_environment()
    {
        string? before = Environment.GetEnvironmentVariable("GENDERRECOGNITION_API_KEY");
        try
        {
            Environment.SetEnvironmentVariable("GENDERRECOGNITION_API_KEY", null);
            var missing = Assert.Throws<GenderRecognitionException>(() => new GenderRecognitionClient());
            Assert.Contains("Missing API key", missing.Message);
            Assert.Contains("GENDERRECOGNITION_API_KEY", missing.Message);
            Assert.Throws<GenderRecognitionException>(() => new GenderRecognitionClient("   "));
            Assert.Throws<GenderRecognitionException>(() => new GenderRecognitionClient(new GenderRecognitionClientOptions()));

            using var api = new MockApi(Always(NameOk));
            Environment.SetEnvironmentVariable("GENDERRECOGNITION_API_KEY", " env-key ");
            using (var client = new GenderRecognitionClient(new GenderRecognitionClientOptions { BaseUrl = api.BaseUrl }))
            {
                await client.GenderByNameAsync("Alex", "Valen");
            }
            Assert.Equal("env-key", api.Requests[0].Header("apiKey"));

            // An explicit key wins over the environment.
            using (var client = new GenderRecognitionClient(new GenderRecognitionClientOptions { ApiKey = "option-key", BaseUrl = api.BaseUrl }))
            {
                await client.GenderByNameAsync("Alex", "Valen");
            }
            Assert.Equal("option-key", api.Requests[1].Header("apiKey"));
        }
        finally
        {
            Environment.SetEnvironmentVariable("GENDERRECOGNITION_API_KEY", before);
        }
    }

    [Fact]
    public void Bad_client_options_are_refused()
    {
        static GenderRecognitionClient With(Action<GenderRecognitionClientOptions> set)
        {
            var options = new GenderRecognitionClientOptions { ApiKey = "k" };
            set(options);
            return new GenderRecognitionClient(options);
        }

        Assert.ThrowsAny<ArgumentException>(() => With(o => o.Timeout = TimeSpan.Zero));
        Assert.ThrowsAny<ArgumentException>(() => With(o => o.Timeout = TimeSpan.FromSeconds(-1)));
        Assert.ThrowsAny<ArgumentException>(() => With(o => o.Timeout = TimeSpan.FromDays(30)));
        Assert.ThrowsAny<ArgumentException>(() => With(o => o.MaxRetries = -1));
        Assert.ThrowsAny<ArgumentException>(() => With(o => o.BaseUrl = "api.genderrecognition.com"));
        Assert.ThrowsAny<ArgumentException>(() => With(o => o.BaseUrl = "ftp://example.com"));
        Assert.ThrowsAny<ArgumentException>(() => With(o => o.Headers["X-Bad"] = "a\r\nb"));
        Assert.ThrowsAny<ArgumentException>(() => With(o => o.Headers["Content-Length"] = "5"));
        Assert.Throws<GenderRecognitionException>(() => new GenderRecognitionClient("bad\nkey"));
        Assert.Throws<ArgumentNullException>(() => new GenderRecognitionClient((GenderRecognitionClientOptions)null!));
        With(o => o.Timeout = TimeSpan.FromMilliseconds(1)).Dispose();
    }

    [Fact]
    public async Task Bad_per_call_options_are_refused_before_any_request()
    {
        using var api = new MockApi(Always(NameOk));
        using var client = api.Client();
        await Assert.ThrowsAnyAsync<ArgumentException>(() => client.GenderByNameAsync("Alex", "Valen", new RequestOptions { Timeout = TimeSpan.Zero }));
        await Assert.ThrowsAnyAsync<ArgumentException>(() => client.GenderByNameAsync("Alex", "Valen", new RequestOptions { MaxRetries = -1 }));
        await Assert.ThrowsAnyAsync<ArgumentException>(() => client.VoiceAgeAsync(FileInput.FromBytes(Samples.Wav()), new RequestOptions { MaxRetries = -2 }));
        await Assert.ThrowsAnyAsync<ArgumentException>(() => client.GenderByVoiceAsync(FileInput.FromBytes(Samples.Wav()), (VoiceModel)9));
        await Assert.ThrowsAnyAsync<ArgumentException>(() => client.VoiceAgeAsync(null!));
        Assert.Empty(api.Requests);
    }

    [Fact]
    public async Task Name_endpoints_post_json_with_the_key_and_return_typed_results()
    {
        using var api = new MockApi((request, _) => request.Path switch
        {
            "/v1/voice-gender-recognition/api/name" => new Reply(Json: NameOk),
            "/v1/voice-gender-recognition/api/age" => new Reply(Json: "{\"success\":true,\"name\":\"Alex Valen\",\"age\":34.5,\"confidence\":70,\"remainingRequests\":2998,\"newField\":{\"a\":1}}"),
            "/v1/voice-gender-recognition/api/ethnicity" => new Reply(Json: "{\"success\":true,\"name\":\"Alex Valen\",\"ethnicity\":null,\"confidence\":0,\"message\":\"No estimate\"}"),
            "/v1/voice-gender-recognition/api/language" => new Reply(Json: "{\"success\":true,\"name\":\"Alex Valen\",\"language\":\"English\",\"confidence\":\"91.5\"}"),
            _ => new Reply(Status: 404, Json: "{\"error\":\"Route not found\"}"),
        });
        using var client = api.Client();

        GenderByNameResult gender = await client.GenderByNameAsync(" Alex ", " Valen ");
        Assert.True(gender.Success);
        Assert.Equal("Alex Valen", gender.Name);
        Assert.Equal("Unisex", gender.Gender);
        Assert.Equal(85, gender.Confidence);
        Assert.Equal(2999, gender.RemainingRequests);

        AgeByNameResult age = await client.AgeByNameAsync("Alex", "Valen");
        Assert.Equal(34.5, age.Age);
        Assert.Equal(70, age.Confidence);
        // A field this version does not know is kept, and does not break parsing.
        Assert.Equal(1, age.AdditionalFields!["newField"].GetProperty("a").GetInt32());

        EthnicityByNameResult ethnicity = await client.EthnicityByNameAsync("Alex", "Valen");
        Assert.Null(ethnicity.Ethnicity);
        Assert.Equal(0, ethnicity.Confidence);
        Assert.Equal("No estimate", ethnicity.Message);
        Assert.Null(ethnicity.RemainingRequests);

        LanguageByNameResult language = await client.LanguageByNameAsync("Alex", "Valen");
        Assert.Equal("English", language.Language);
        Assert.Equal(91.5, language.Confidence);

        Assert.Equal(4, api.Requests.Count);
        string[] paths =
        {
            "/v1/voice-gender-recognition/api/name", "/v1/voice-gender-recognition/api/age",
            "/v1/voice-gender-recognition/api/ethnicity", "/v1/voice-gender-recognition/api/language",
        };
        for (int i = 0; i < 4; i++)
        {
            Recorded request = api.Requests[i];
            Assert.Equal("POST", request.Method);
            Assert.Equal(paths[i], request.Path);
            Assert.Equal("test-key", request.Header("apiKey"));
            Assert.Contains("apiKey: test-key", request.HeaderLines); // the header name as documented
            Assert.Equal("application/json", request.Header("Content-Type"));
            Assert.Equal("application/json", request.Header("Accept"));
            Assert.Equal("genderrecognition-dotnet/1.1.0", request.Header("User-Agent"));
            Assert.Equal("{\"firstName\":\"Alex\",\"lastName\":\"Valen\"}", request.Text);
        }
    }

    [Fact]
    public async Task Account_sends_a_get_with_the_key_and_no_body_and_returns_the_credits_left()
    {
        using var api = new MockApi(Always("{\"success\":true,\"remainingRequests\":135}"));
        using var client = api.Client();

        AccountResult account = await client.AccountAsync();
        Assert.True(account.Success);
        Assert.Equal(135, account.RemainingRequests);

        Recorded request = Assert.Single(api.Requests);
        Assert.Equal("GET", request.Method);
        Assert.Equal("/v1/account", request.Path);
        Assert.Equal("test-key", request.Header("apiKey"));
        Assert.Equal("genderrecognition-dotnet/1.1.0", request.Header("User-Agent"));
        Assert.Null(request.Header("Content-Type"));
        Assert.Null(request.Header("Content-Length"));
        Assert.Empty(request.Body);
    }

    [Fact]
    public async Task Account_with_an_invalid_key_throws_the_authentication_exception()
    {
        using var api = new MockApi((_, _) => new Reply(Status: 401, Json: "{\"error\":\"Invalid API key\",\"code\":\"INVALID_API_KEY\"}"));
        using var client = api.Client();

        var error = await Assert.ThrowsAsync<AuthenticationException>(() => client.AccountAsync());
        Assert.Equal(401, error.StatusCode);
        Assert.Equal("Invalid API key", error.Message);
        Assert.Equal("INVALID_API_KEY", error.Code);
        Assert.Single(api.Requests);
    }

    [Fact]
    public async Task Names_are_checked_before_any_request_is_sent()
    {
        using var api = new MockApi(Always(NameOk));
        using var client = api.Client();
        await Assert.ThrowsAsync<ArgumentException>(() => client.GenderByNameAsync(""));
        await Assert.ThrowsAsync<ArgumentException>(() => client.GenderByNameAsync("   ", "Valen"));
        await Assert.ThrowsAsync<ArgumentException>(() => client.GenderByNameAsync(null!));
        await Assert.ThrowsAsync<ArgumentException>(() => client.AgeByNameAsync("Alex", ""));
        await Assert.ThrowsAsync<ArgumentException>(() => client.EthnicityByNameAsync("Alex", "  "));
        await Assert.ThrowsAsync<ArgumentException>(() => client.LanguageByNameAsync("Alex", null!));
        Assert.Empty(api.Requests);
    }

    [Fact]
    public async Task Gender_by_name_works_with_a_first_name_alone()
    {
        using var api = new MockApi(Always(NameOk));
        using var client = api.Client();
        await client.GenderByNameAsync("Maria");
        await client.GenderByNameAsync("Maria", "  ");
        await client.GenderByNameAsync("Zoë", "Müller");
        Assert.Equal("{\"firstName\":\"Maria\"}", api.Requests[0].Text);
        Assert.Equal("{\"firstName\":\"Maria\"}", api.Requests[1].Text);
        Assert.Equal("Zoë", api.Requests[2].Json.GetProperty("firstName").GetString());
        Assert.Equal("Müller", api.Requests[2].Json.GetProperty("lastName").GetString());
    }

    [Fact]
    public async Task The_voice_model_picks_the_endpoint()
    {
        using var api = new MockApi(Always("{\"success\":true,\"gender\":\"female\",\"confidence\":97.2}"));
        using var client = api.Client();
        GenderByVoiceResult result = await client.GenderByVoiceAsync(FileInput.FromBytes(Samples.Wav()));
        await client.GenderByVoiceAsync(FileInput.FromBytes(Samples.Wav()), VoiceModel.V1);
        await client.GenderByVoiceAsync(FileInput.FromBytes(Samples.Wav()), VoiceModel.V2);
        await client.GenderByVoiceAsync(FileInput.FromBytes(Samples.Wav()), VoiceModel.V3);
        Assert.Equal("female", result.Gender);
        Assert.Equal(97.2, result.Confidence);
        Assert.Equal(
            new[]
            {
                "/v1/voice-gender-recognition/api", "/v1/voice-gender-recognition/api",
                "/v1/voice-gender-recognition/api/v2", "/v1/voice-gender-recognition/api/v3",
            },
            api.Requests.Select(request => request.Path).ToArray());
    }

    public static TheoryData<string, string, string, string> FileEndpoints => new()
    {
        { "genderByVoice", "/v1/voice-gender-recognition/api", "audio.wav", "audio/wav" },
        { "voiceAge", "/v1/voice-age/api", "audio.wav", "audio/wav" },
        { "deepfake", "/v1/deep-voice-fake/api", "audio.wav", "audio/wav" },
        { "speechEmotion", "/v1/speech-emotion/api", "audio.wav", "audio/wav" },
        { "audioQuality", "/v1/audio/quality/api", "audio.wav", "audio/wav" },
        { "genderByImage", "/v1/image-gender/api", "image.png", "image/png" },
        { "ageByImage", "/v1/image-gender/api/age", "image.png", "image/png" },
        { "validateCsv", "/v1/voice-gender-recognition/api/csv/validate", "names.csv", "text/csv" },
        { "processCsv", "/v1/voice-gender-recognition/api/csv", "names.csv", "text/csv" },
    };

    [Theory]
    [MemberData(nameof(FileEndpoints))]
    public async Task Every_file_endpoint_uploads_to_its_documented_path_and_field(string call, string path, string fileName, string contentType)
    {
        using var api = new MockApi(Always("{\"success\":true}"));
        using var client = api.Client();
        byte[] csv = Encoding.UTF8.GetBytes("firstName,lastName\nAlex,Valen\n");
        byte[] data = contentType == "text/csv" ? csv : contentType == "image/png" ? Samples.Png : Samples.Wav();
        FileInput file = FileInput.FromBytes(data);
        switch (call)
        {
            case "genderByVoice": await client.GenderByVoiceAsync(file); break;
            case "voiceAge": await client.VoiceAgeAsync(file); break;
            case "deepfake": await client.DeepfakeVoiceDetectionAsync(file); break;
            case "speechEmotion": await client.SpeechEmotionAsync(file); break;
            case "audioQuality": await client.AudioQualityAsync(file); break;
            case "genderByImage": await client.GenderByImageAsync(file); break;
            case "ageByImage": await client.AgeByImageAsync(file); break;
            case "validateCsv": await client.ValidateCsvAsync(file); break;
            case "processCsv": await client.ProcessCsvAsync(file); break;
            default: throw new InvalidOperationException(call);
        }

        Recorded request = Assert.Single(api.Requests);
        Assert.Equal("POST", request.Method);
        Assert.Equal(path, request.Path);
        Assert.Equal("test-key", request.Header("apiKey"));
        Assert.Equal("application/json", request.Header("Accept"));
        Assert.Equal("genderrecognition-dotnet/1.1.0", request.Header("User-Agent"));
        Assert.Equal(request.Body.Length.ToString(), request.Header("Content-Length"));
        FormPart part = Assert.Single(Form.Parse(request));
        Assert.Equal("file", part.Name);
        Assert.Equal(fileName, part.FileName);
        Assert.Equal(contentType, part.ContentType);
        Assert.Equal(data, part.Data);
    }

    [Fact]
    public async Task A_local_path_is_read_and_keeps_its_name()
    {
        string folder = Directory.CreateTempSubdirectory("gvr-sdk-test").FullName;
        try
        {
            string path = Path.Combine(folder, "my call.MP3");
            byte[] data = { 0x49, 0x44, 0x33, 0x04, 0x00, 0x01, 0x02 };
            await File.WriteAllBytesAsync(path, data);
            using var api = new MockApi();
            using var client = api.Client();

            await client.VoiceAgeAsync(path); // a string is a path
            await client.VoiceAgeAsync(FileInput.FromPath(path, fileName: "renamed.wav"));
            await client.VoiceAgeAsync(new Uri(path).AbsoluteUri); // file: URL
            await using (FileStream stream = File.OpenRead(path))
            {
                await client.VoiceAgeAsync(FileInput.FromStream(stream));
            }

            FormPart first = Assert.Single(Form.Parse(api.Requests[0]));
            Assert.Equal("my call.MP3", first.FileName);
            Assert.Equal("audio/mpeg", first.ContentType);
            Assert.Equal(data, first.Data);
            FormPart second = Assert.Single(Form.Parse(api.Requests[1]));
            Assert.Equal("renamed.wav", second.FileName);
            Assert.Equal("audio/wav", second.ContentType);
            Assert.Equal("my call.MP3", Form.Parse(api.Requests[2])[0].FileName);
            Assert.Equal("my call.MP3", Form.Parse(api.Requests[3])[0].FileName);
            Assert.Equal(data, Form.Parse(api.Requests[3])[0].Data);

            // A file that can't be read throws .NET's own exception, before any request.
            await Assert.ThrowsAsync<FileNotFoundException>(() => client.VoiceAgeAsync(Path.Combine(folder, "missing.wav")));
            Assert.Equal(4, api.Requests.Count);
        }
        finally
        {
            Directory.Delete(folder, true);
        }
    }

    [Fact]
    public async Task Bytes_and_streams_get_a_name_and_type_from_their_first_bytes()
    {
        using var api = new MockApi();
        using var client = api.Client();
        await client.GenderByImageAsync(FileInput.FromBytes(Samples.Jpeg));
        await client.GenderByImageAsync(FileInput.FromStream(new MemoryStream(Samples.Png)));
        await client.VoiceAgeAsync(FileInput.FromBytes(new byte[] { 1, 2, 3, 4, 5 }));
        await client.VoiceAgeAsync(FileInput.FromStream(new MemoryStream(Samples.Wav()), "call.wav"));
        await client.VoiceAgeAsync(FileInput.FromBytes(Samples.Wav(), "clip.bin", "audio/flac"));

        FormPart jpeg = Form.Parse(api.Requests[0])[0];
        Assert.Equal(("image.jpg", "image/jpeg"), (jpeg.FileName, jpeg.ContentType));
        Assert.Equal(Samples.Jpeg, jpeg.Data);
        FormPart png = Form.Parse(api.Requests[1])[0];
        Assert.Equal(("image.png", "image/png"), (png.FileName, png.ContentType));
        Assert.Equal(Samples.Png, png.Data);
        FormPart unknown = Form.Parse(api.Requests[2])[0];
        Assert.Equal(("audio", "application/octet-stream"), (unknown.FileName, unknown.ContentType));
        FormPart named = Form.Parse(api.Requests[3])[0];
        Assert.Equal(("call.wav", "audio/wav"), (named.FileName, named.ContentType));
        Assert.Equal(Samples.Wav(), named.Data);
        FormPart typed = Form.Parse(api.Requests[4])[0];
        Assert.Equal(("clip.bin.flac", "audio/flac"), (typed.FileName, typed.ContentType));
    }

    [Fact]
    public async Task A_stream_is_read_from_its_position_and_left_open()
    {
        using var api = new MockApi();
        using var client = api.Client();
        var stream = new MemoryStream(new byte[] { 9, 9, 1, 2, 3 });
        stream.Position = 2;
        await client.VoiceAgeAsync(FileInput.FromStream(stream, "a.wav"));
        Assert.Equal(new byte[] { 1, 2, 3 }, Form.Parse(api.Requests[0])[0].Data);
        Assert.True(stream.CanRead);
    }

    [Fact]
    public async Task The_name_sent_always_ends_in_an_extension_the_api_accepts()
    {
        using var api = new MockApi();
        using var client = api.Client();
        var cases = new (string Given, string Sent)[]
        {
            ("voice", "voice.wav"), ("voice.wave", "voice.wave.wav"), ("voice.WAV", "voice.WAV"),
            ("voice.txt", "voice.txt.wav"), ("clip.mp4", "clip.mp4"), ("  spaced.ogg  ", "spaced.ogg"),
            ("say \"hi\".wav", "say %22hi%22.wav"), ("ünï.wav", "ünï.wav"),
        };
        foreach (var (given, _) in cases) await client.VoiceAgeAsync(FileInput.FromBytes(Samples.Wav(), given));
        for (int i = 0; i < cases.Length; i++) Assert.Equal(cases[i].Sent, Form.Parse(api.Requests[i])[0].FileName);

        await client.ValidateCsvAsync(FileInput.FromBytes(Encoding.UTF8.GetBytes("firstName\nAlex"), "list.txt"));
        FormPart csv = Form.Parse(api.Requests[cases.Length])[0];
        Assert.Equal(("list.txt.csv", "text/csv"), (csv.FileName, csv.ContentType));
        await client.GenderByImageAsync(FileInput.FromBytes(Samples.Png, "photo"));
        Assert.Equal("photo.png", Form.Parse(api.Requests[cases.Length + 1])[0].FileName);
    }

    [Fact]
    public async Task Web_urls_and_file_contents_are_not_read_as_paths()
    {
        using var api = new MockApi();
        using var client = api.Client();
        var url = await Assert.ThrowsAsync<ArgumentException>(() => client.VoiceAgeAsync("https://example.com/a.wav"));
        Assert.Contains("GenderByVoiceUrlAsync", url.Message);
        await Assert.ThrowsAsync<ArgumentException>(() => client.GenderByImageAsync("HTTP://example.com/a.png"));
        var contents = await Assert.ThrowsAsync<ArgumentException>(() => client.ValidateCsvAsync("firstName,lastName\nAlex,Valen\n"));
        Assert.Contains("file contents", contents.Message);
        Assert.Empty(api.Requests);
    }

    [Fact]
    public async Task Gender_by_voice_url_sends_the_url_as_json()
    {
        using var api = new MockApi(Always("{\"success\":true,\"gender\":\"male\",\"info\":\"slow\"}"));
        using var client = api.Client();
        GenderByVoiceResult result = await client.GenderByVoiceUrlAsync(" https://example.com/voice.wav ");
        await client.GenderByVoiceUrlAsync(new Uri("https://example.com/a b.wav"));
        Assert.Equal("male", result.Gender);
        Assert.Null(result.Confidence);
        Assert.Equal("slow", result.Info);
        Assert.Equal("/v1/voice-gender-recognition/api/url", api.Requests[0].Path);
        Assert.Equal("application/json", api.Requests[0].Header("Content-Type"));
        Assert.Equal("{\"url\":\"https://example.com/voice.wav\"}", api.Requests[0].Text);
        Assert.Equal("https://example.com/a%20b.wav", api.Requests[1].Json.GetProperty("url").GetString());

        await Assert.ThrowsAsync<ArgumentException>(() => client.GenderByVoiceUrlAsync("ftp://example.com/a.wav"));
        await Assert.ThrowsAsync<ArgumentException>(() => client.GenderByVoiceUrlAsync("call.wav"));
        await Assert.ThrowsAsync<ArgumentException>(() => client.GenderByVoiceUrlAsync("https://example.com/a b.wav"));
        await Assert.ThrowsAsync<ArgumentException>(() => client.GenderByVoiceUrlAsync((string)null!));
        Assert.Equal(2, api.Requests.Count);
    }

    [Fact]
    public async Task Speaker_verification_sends_reference_and_candidate_files()
    {
        using var api = new MockApi(Always(
            "{\"success\":true,\"same_speaker\":true,\"similarity\":91.2,\"threshold\":70," +
            "\"reference_audio\":{\"duration\":3.1,\"sample_rate\":16000.0},\"candidate_audio\":{\"duration\":2.5,\"sample_rate\":8000,\"codec\":\"pcm\"}}"));
        using var client = api.Client();
        byte[] other = { (byte)'f', (byte)'L', (byte)'a', (byte)'C', 0, 1 };
        SpeakerVerificationResult result = await client.SpeakerVerificationAsync(FileInput.FromBytes(Samples.Wav(), "enrolled.wav"), FileInput.FromBytes(other));

        Assert.True(result.SameSpeaker);
        Assert.Equal(91.2, result.Similarity);
        Assert.Equal(70, result.Threshold);
        Assert.Equal(16000, result.ReferenceAudio!.SampleRate);
        Assert.Equal(2.5, result.CandidateAudio!.Duration);
        Assert.Equal("pcm", result.CandidateAudio.AdditionalFields!["codec"].GetString());

        Recorded request = Assert.Single(api.Requests);
        Assert.Equal("/v1/speaker-verification/api", request.Path);
        List<FormPart> parts = Form.Parse(request);
        Assert.Equal(2, parts.Count);
        Assert.Equal(("reference", "enrolled.wav", "audio/wav"), (parts[0].Name, parts[0].FileName, parts[0].ContentType));
        Assert.Equal(Samples.Wav(), parts[0].Data);
        Assert.Equal(("candidate", "audio.flac", "audio/flac"), (parts[1].Name, parts[1].FileName, parts[1].ContentType));
        Assert.Equal(other, parts[1].Data);
    }

    [Fact]
    public async Task Process_csv_returns_typed_json_by_default_and_csv_text_on_request()
    {
        const string json =
            "{\"success\":true,\"data\":[{\"first_name\":\"Alex\",\"last_name\":\"Valen\",\"gender\":\"Unisex\",\"genderProbability\":85," +
            "\"age\":34,\"ageProbability\":60,\"ethnicity\":null,\"ethnicityProbability\":null,\"language\":\"English\",\"languageProbability\":90}," +
            "{\"first_name\":\"\",\"last_name\":\"\",\"error\":\"Missing name\",\"gender\":null}]," +
            "\"summary\":{\"totalRows\":2,\"processedRows\":1,\"remainingRequests\":2998}}";
        const string csvText = "first_name,last_name,gender\r\nAlex,Valen,Unisex\r\n";
        using var api = new MockApi((request, _) =>
            request.Text.Contains("responseFormat") ? new Reply(Text: csvText, Headers: new() { ["Content-Type"] = "text/csv; charset=utf-8" }) : new Reply(Json: json));
        using var client = api.Client();
        byte[] csv = Encoding.UTF8.GetBytes("first_name,last_name\nAlex,Valen\n,\n");

        CsvProcessResult result = await client.ProcessCsvAsync(FileInput.FromBytes(csv, "people.csv"));
        Assert.Equal(2, result.Data.Count);
        Assert.Equal("Unisex", result.Data[0].Gender);
        Assert.Equal(85, result.Data[0].GenderProbability);
        Assert.Equal(34, result.Data[0].Age);
        Assert.Null(result.Data[0].Ethnicity);
        Assert.Equal("English", result.Data[0].Language);
        Assert.Equal("Alex", result.Data[0].AdditionalFields!["first_name"].GetString());
        Assert.Equal("Missing name", result.Data[1].Error);
        Assert.Null(result.Data[1].Gender);
        Assert.Equal(2, result.Summary!.TotalRows);
        Assert.Equal(1, result.Summary.ProcessedRows);
        Assert.Equal(2998, result.Summary.RemainingRequests);

        string text = await client.ProcessCsvAsTextAsync(FileInput.FromBytes(csv, "people.csv"));
        Assert.Equal(csvText, text);

        Assert.Equal("/v1/voice-gender-recognition/api/csv", api.Requests[0].Path);
        Assert.Equal("application/json", api.Requests[0].Header("Accept"));
        FormPart only = Assert.Single(Form.Parse(api.Requests[0]));
        Assert.Equal(("file", "people.csv", "text/csv"), (only.Name, only.FileName, only.ContentType));

        Assert.Equal("/v1/voice-gender-recognition/api/csv", api.Requests[1].Path);
        Assert.Equal("text/csv, application/json", api.Requests[1].Header("Accept"));
        List<FormPart> parts = Form.Parse(api.Requests[1]);
        Assert.Equal(2, parts.Count);
        Assert.Equal(("file", "people.csv"), (parts[0].Name, parts[0].FileName));
        Assert.Equal(csv, parts[0].Data);
        Assert.Equal(("responseFormat", null, "csv"), (parts[1].Name, parts[1].FileName, parts[1].Text));
    }

    [Fact]
    public async Task Validate_csv_returns_the_row_count_and_headers()
    {
        using var api = new MockApi(Always(
            "{\"success\":true,\"csvInfo\":{\"rowCount\":2,\"headers\":[\"firstName\",\"lastName\"],\"sampleData\":[{\"firstName\":\"Alex\",\"lastName\":\"Valen\"}]}," +
            "\"userInfo\":{\"remainingRequests\":2999,\"canProcess\":true}}"));
        using var client = api.Client();
        CsvValidationResult result = await client.ValidateCsvAsync(FileInput.FromBytes(Encoding.UTF8.GetBytes("firstName,lastName\nAlex,Valen\n")));
        Assert.Equal(2, result.CsvInfo!.RowCount);
        Assert.Equal(new[] { "firstName", "lastName" }, result.CsvInfo.Headers);
        Assert.Equal("Valen", result.CsvInfo.SampleData[0]["lastName"]);
        Assert.Equal(2999, result.UserInfo!.RemainingRequests);
        Assert.True(result.UserInfo.CanProcess);
    }

    [Fact]
    public async Task Voice_and_image_results_are_typed()
    {
        using var api = new MockApi((request, _) => request.Path switch
        {
            "/v1/voice-age/api" => new Reply(Json: "{\"success\":true,\"estimated_age_years\":31.4,\"confidence\":80,\"probabilities\":{\"male\":10,\"female\":88.5,\"child\":1.5,\"other\":0}}"),
            "/v1/deep-voice-fake/api" => new Reply(Json: "{\"success\":true,\"prediction\":\"fake\",\"confidence\":93,\"probabilities\":{\"real\":7,\"fake\":93}}"),
            "/v1/speech-emotion/api" => new Reply(Json: "{\"success\":true,\"predicted_emotion\":\"happy\",\"confidence\":77,\"expressions\":{\"happy\":77,\"sad\":3.5}}"),
            "/v1/audio/quality/api" => new Reply(Json:
                "{\"success\":true,\"quality_score\":null,\"quality_label\":null,\"mos_score\":null,\"speech\":{\"detected\":false,\"duration\":0,\"ratio\":null}," +
                "\"noise\":{\"level\":null,\"snr_db\":null},\"volume\":{\"too_quiet\":true,\"rms_dbfs\":-60.2},\"clipping\":{\"detected\":false,\"ratio\":0}," +
                "\"audio\":{\"duration\":1.5,\"sample_rate\":44100,\"channels\":2},\"message\":\"No speech detected\"}"),
            "/v1/image-gender/api" => new Reply(Json: "{\"success\":true,\"detections\":[{\"category\":\"face\",\"gender\":\"female\",\"probability\":98.1,\"box\":[1,2,3,4]}]}"),
            "/v1/image-gender/api/age" => new Reply(Json: "{\"success\":true,\"detections\":[{\"age\":27,\"probability\":88},{\"age\":41.5,\"probability\":70}]}"),
            _ => new Reply(Status: 404),
        });
        using var client = api.Client();
        FileInput wav = FileInput.FromBytes(Samples.Wav());

        VoiceAgeResult age = await client.VoiceAgeAsync(wav);
        Assert.Equal(31.4, age.EstimatedAgeYears);
        Assert.Equal(88.5, age.Probabilities!.Female);
        Assert.Equal(1.5, age.Probabilities.Child);
        Assert.True(age.Probabilities.AdditionalFields!.ContainsKey("other"));

        DeepfakeVoiceResult fake = await client.DeepfakeVoiceDetectionAsync(wav);
        Assert.Equal("fake", fake.Prediction);
        Assert.Equal(93, fake.Probabilities!.Fake);

        SpeechEmotionResult emotion = await client.SpeechEmotionAsync(wav);
        Assert.Equal("happy", emotion.PredictedEmotion);
        Assert.Equal(3.5, emotion.Expressions["sad"]);

        AudioQualityResult quality = await client.AudioQualityAsync(wav);
        Assert.Null(quality.QualityScore);
        Assert.Null(quality.QualityLabel);
        Assert.False(quality.Speech!.Detected);
        Assert.Null(quality.Noise!.Level);
        Assert.True(quality.Volume!.TooQuiet);
        Assert.Equal(-60.2, quality.Volume.RmsDbfs);
        Assert.Equal(0, quality.Clipping!.Ratio);
        Assert.Equal(44100, quality.Audio!.SampleRate);
        Assert.Equal(2, quality.Audio.Channels);
        Assert.Equal("No speech detected", quality.Message);

        GenderByImageResult faces = await client.GenderByImageAsync(FileInput.FromBytes(Samples.Png));
        ImageGenderDetection face = Assert.Single(faces.Detections);
        Assert.Equal(("face", "female", 98.1), (face.Category, face.Gender, face.Probability));
        Assert.Equal(JsonValueKind.Array, face.AdditionalFields!["box"].ValueKind);

        AgeByImageResult ages = await client.AgeByImageAsync(FileInput.FromBytes(Samples.Png));
        Assert.Equal(new[] { 27, 41.5 }, ages.Detections.Select(d => d.Age).ToArray());
    }

    public static TheoryData<int, string, bool, Type, string> ErrorCases => new()
    {
        { 401, "{\"error\":\"API key is required\"}", true, typeof(AuthenticationException), "API key is required" },
        { 404, "{\"error\":\"Invalid API key\"}", true, typeof(AuthenticationException), "Invalid API key" },
        { 404, "{\"error\":\"Route not found\"}", true, typeof(NotFoundException), "Route not found" },
        { 400, Quota, true, typeof(QuotaExceededException), "API rate limit exceeded" },
        { 400, "{\"error\":\"Insufficient remaining requests\"}", true, typeof(QuotaExceededException), "Insufficient remaining requests" },
        { 402, "{}", true, typeof(QuotaExceededException), "Request failed with HTTP 402" },
        { 400, "{\"error\":\"First name is required\"}", true, typeof(BadRequestException), "First name is required" },
        { 403, "{\"message\":\"Forbidden by proxy\"}", true, typeof(BadRequestException), "Forbidden by proxy" },
        { 415, "Unsupported", false, typeof(BadRequestException), "Request failed with HTTP 415: Unsupported" },
        { 429, "{\"error\":\"Too many requests from this IP, please try again after some time\",\"status\":429}", true, typeof(RateLimitException), "Too many requests from this IP, please try again after some time" },
        { 500, "{\"error\":\"Internal server error\"}", true, typeof(InternalServerException), "Internal server error" },
        { 502, "<html><body>Bad gateway</body></html>", false, typeof(InternalServerException), "Request failed with HTTP 502" },
    };

    [Theory]
    [MemberData(nameof(ErrorCases))]
    public async Task Http_errors_become_typed_exceptions(int status, string body, bool isJson, Type expected, string message)
    {
        using var api = new MockApi((_, _) => isJson ? new Reply(Status: status, Json: body) : new Reply(Status: status, Text: body));
        using var client = api.Client(o => o.MaxRetries = 0);
        Exception thrown = await Assert.ThrowsAnyAsync<GenderRecognitionException>(() => client.GenderByNameAsync("Alex", "Valen"));
        Assert.Equal(expected, thrown.GetType());
        var error = Assert.IsAssignableFrom<ApiException>(thrown);
        Assert.Equal(status, error.StatusCode);
        Assert.Equal(message, error.Message);
        Assert.Equal(body, error.ResponseBody);
        Assert.Equal(isJson, error.ResponseJson.HasValue);
        Assert.Single(api.Requests);
    }

    [Fact]
    public async Task A_quota_error_carries_the_apis_details()
    {
        using var api = new MockApi((_, _) => new Reply(Status: 400, Json: Quota));
        using var client = api.Client();
        var error = await Assert.ThrowsAsync<QuotaExceededException>(() => client.VoiceAgeAsync(FileInput.FromBytes(Samples.Wav())));
        Assert.Equal(400, error.StatusCode);
        Assert.Equal("RATE_LIMIT_EXCEEDED", error.Code);
        Assert.Equal("Required: 5, available: 0", error.DetailedMessage);
        Assert.Equal(300, error.Details!["limit"].GetInt32());
        Assert.Equal("2027-01-01", error.Details["reset_date"].GetString());
        Assert.Equal("Upgrade your plan", error.SuggestedAction);
        Assert.StartsWith("application/json", error.Headers["content-type"]);
        Assert.False(error.ResponseJson!.Value.GetProperty("success").GetBoolean());
        Assert.Single(api.Requests); // a 400 is not retried
    }

    [Fact]
    public async Task Retries_503_and_429_honouring_retry_after_then_succeeds()
    {
        using var api = new MockApi((_, count) => count < 3
            ? new Reply(Status: count == 1 ? 503 : 429, Json: "{\"error\":\"busy\"}", Headers: new() { ["Retry-After"] = "0" })
            : new Reply(Json: NameOk));
        using var client = api.Client();
        GenderByNameResult result = await client.GenderByNameAsync("Alex", "Valen");
        Assert.Equal("Unisex", result.Gender);
        Assert.Equal(3, api.Requests.Count);
        // Every attempt sends the same complete request.
        Assert.All(api.Requests, request => Assert.Equal(api.Requests[0].Text, request.Text));
        Assert.All(api.Requests, request => Assert.Equal("test-key", request.Header("apiKey")));
    }

    [Fact]
    public async Task Retry_after_sets_the_wait()
    {
        using var api = new MockApi((_, count) => count == 1
            ? new Reply(Status: 429, Json: "{\"error\":\"busy\"}", Headers: new() { ["Retry-After"] = "1" })
            : new Reply(Json: "{\"success\":true}"));
        using var client = api.Client();
        var watch = Stopwatch.StartNew();
        await client.VoiceAgeAsync(FileInput.FromBytes(Samples.Wav()));
        watch.Stop();
        Assert.Equal(2, api.Requests.Count);
        // The backoff alone would wait at most 625 ms before the first retry.
        Assert.InRange(watch.ElapsedMilliseconds, 950, 5000);
        Assert.Equal(api.Requests[0].Body.Length, api.Requests[1].Body.Length);
    }

    [Fact]
    public async Task Retries_stop_at_max_retries_and_zero_turns_them_off()
    {
        using var api = new MockApi((_, _) => new Reply(Status: 503, Json: "{\"error\":\"down\"}", Headers: new() { ["Retry-After"] = "0" }));
        using var client = api.Client();
        await Assert.ThrowsAsync<InternalServerException>(() => client.GenderByNameAsync("Alex", "Valen"));
        Assert.Equal(3, api.Requests.Count); // the default: 2 retries

        await Assert.ThrowsAsync<InternalServerException>(() => client.GenderByNameAsync("Alex", "Valen", new RequestOptions { MaxRetries = 0 }));
        Assert.Equal(4, api.Requests.Count);

        using var none = api.Client(o => o.MaxRetries = 0);
        await Assert.ThrowsAsync<InternalServerException>(() => none.GenderByNameAsync("Alex", "Valen"));
        Assert.Equal(5, api.Requests.Count);

        await Assert.ThrowsAsync<InternalServerException>(() => none.GenderByNameAsync("Alex", "Valen", new RequestOptions { MaxRetries = 1 }));
        Assert.Equal(7, api.Requests.Count);
    }

    [Theory]
    [InlineData(408, true)]
    [InlineData(500, true)]
    [InlineData(502, true)]
    [InlineData(504, true)]
    [InlineData(400, false)]
    [InlineData(401, false)]
    [InlineData(404, false)]
    [InlineData(501, false)]
    public async Task Only_some_statuses_are_retried(int status, bool retried)
    {
        using var api = new MockApi((_, count) => count == 1
            ? new Reply(Status: status, Json: "{\"error\":\"x\"}", Headers: new() { ["Retry-After"] = "0" })
            : new Reply(Json: NameOk));
        using var client = api.Client(o => o.MaxRetries = 1);
        if (retried) await client.GenderByNameAsync("Alex", "Valen");
        else await Assert.ThrowsAnyAsync<ApiException>(() => client.GenderByNameAsync("Alex", "Valen"));
        Assert.Equal(retried ? 2 : 1, api.Requests.Count);
    }

    [Fact]
    public async Task Process_csv_does_not_retry_unless_asked()
    {
        using var api = new MockApi((_, count) => count % 2 == 1
            ? new Reply(Status: 503, Json: "{\"error\":\"down\"}", Headers: new() { ["Retry-After"] = "0" })
            : new Reply(Json: "{\"success\":true,\"data\":[]}"));
        using var client = api.Client();
        FileInput csv = FileInput.FromBytes(Encoding.UTF8.GetBytes("firstName,lastName\nAlex,Valen\n"));
        await Assert.ThrowsAsync<InternalServerException>(() => client.ProcessCsvAsync(csv));
        Assert.Single(api.Requests);
        await client.ValidateCsvAsync(csv); // request 2 passes
        await Assert.ThrowsAsync<InternalServerException>(() => client.ProcessCsvAsTextAsync(csv));
        Assert.Equal(3, api.Requests.Count);
        await client.ValidateCsvAsync(csv); // request 4 passes
        CsvProcessResult result = await client.ProcessCsvAsync(csv, new RequestOptions { MaxRetries = 1 });
        Assert.Empty(result.Data);
        Assert.Equal(6, api.Requests.Count);
    }

    [Fact]
    public async Task A_dropped_connection_is_retried_then_reported_as_a_connection_error()
    {
        using (var api = new MockApi((_, count) => count == 1 ? new Reply(Drop: true) : new Reply(Json: NameOk)))
        using (var client = api.Client())
        {
            GenderByNameResult result = await client.GenderByNameAsync("Alex", "Valen");
            Assert.Equal("Unisex", result.Gender);
            Assert.Equal(2, api.Requests.Count);
        }

        using (var api = new MockApi((_, _) => new Reply(Drop: true)))
        using (var client = api.Client(o => o.MaxRetries = 1))
        {
            var error = await Assert.ThrowsAsync<ApiConnectionException>(() => client.GenderByNameAsync("Alex", "Valen"));
            Assert.IsNotType<ApiTimeoutException>(error);
            Assert.StartsWith("Could not reach " + api.BaseUrl, error.Message);
            Assert.NotNull(error.InnerException);
            Assert.Equal(2, api.Requests.Count);
        }

        // Nothing is listening on this address.
        string closed;
        using (var api = new MockApi()) closed = api.BaseUrl;
        using var unreachable = new GenderRecognitionClient(new GenderRecognitionClientOptions { ApiKey = "k", BaseUrl = closed, MaxRetries = 0 });
        var refused = await Assert.ThrowsAsync<ApiConnectionException>(() => unreachable.GenderByNameAsync("Alex"));
        Assert.IsAssignableFrom<GenderRecognitionException>(refused);
    }

    [Fact]
    public async Task A_slow_answer_times_out_without_a_retry()
    {
        using var api = new MockApi((_, _) => new Reply(Json: NameOk, DelayMs: 1500));
        using var client = api.Client(o => o.Timeout = TimeSpan.FromMilliseconds(150));
        var watch = Stopwatch.StartNew();
        var error = await Assert.ThrowsAsync<ApiTimeoutException>(() => client.GenderByNameAsync("Alex", "Valen"));
        Assert.True(watch.ElapsedMilliseconds < 1400, "the call ends at the timeout, not when the answer comes");
        Assert.Equal("No response within 150 ms.", error.Message);
        Assert.IsAssignableFrom<ApiConnectionException>(error);
        Assert.Single(api.Requests);

        // A per-call timeout replaces the client's.
        using var patient = api.Client(o => o.Timeout = TimeSpan.FromSeconds(30));
        await Assert.ThrowsAsync<ApiTimeoutException>(() => patient.VoiceAgeAsync(FileInput.FromBytes(Samples.Wav()), new RequestOptions { Timeout = TimeSpan.FromMilliseconds(100) }));
        Assert.Equal(2, api.Requests.Count);
    }

    [Fact]
    public async Task A_cancellation_token_cancels_the_request_and_the_wait_between_retries()
    {
        using var api = new MockApi((_, _) => new Reply(Json: NameOk, DelayMs: 1500));
        using var client = api.Client();
        using var cancel = new CancellationTokenSource(100);
        var cancelled = await Assert.ThrowsAnyAsync<OperationCanceledException>(() => client.GenderByNameAsync("Alex", "Valen", cancellationToken: cancel.Token));
        Assert.IsNotAssignableFrom<GenderRecognitionException>(cancelled);
        Assert.Single(api.Requests);

        using var already = new CancellationTokenSource();
        already.Cancel();
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => client.GenderByNameAsync("Alex", "Valen", cancellationToken: already.Token));
        Assert.Single(api.Requests);

        using var busy = new MockApi((_, _) => new Reply(Status: 503, Json: "{\"error\":\"down\"}", Headers: new() { ["Retry-After"] = "30" }));
        using var waiting = busy.Client();
        using var during = new CancellationTokenSource(300);
        var watch = Stopwatch.StartNew();
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => waiting.GenderByNameAsync("Alex", "Valen", cancellationToken: during.Token));
        Assert.True(watch.ElapsedMilliseconds < 10000);
        Assert.Single(busy.Requests);
    }

    [Fact]
    public async Task A_success_that_is_not_json_is_an_api_error_and_an_empty_one_is_an_empty_result()
    {
        using var api = new MockApi((_, count) => count switch
        {
            1 => new Reply(Text: "<html>ok</html>"),
            2 => new Reply(Text: ""),
            3 => new Reply(Json: "[1,2]"),
            _ => new Reply(Status: 204),
        });
        using var client = api.Client();
        var error = await Assert.ThrowsAsync<ApiException>(() => client.GenderByNameAsync("Alex", "Valen"));
        Assert.Equal(200, error.StatusCode);
        Assert.Equal("The API returned a response that is not JSON.", error.Message);
        Assert.Equal("<html>ok</html>", error.ResponseBody);

        GenderByNameResult empty = await client.GenderByNameAsync("Alex", "Valen");
        Assert.False(empty.Success);
        Assert.Equal("", empty.Gender);

        var shape = await Assert.ThrowsAsync<ApiException>(() => client.GenderByNameAsync("Alex", "Valen"));
        Assert.Equal("[1,2]", shape.ResponseBody);

        Assert.False((await client.GenderByNameAsync("Alex", "Valen")).Success);
    }

    [Fact]
    public async Task Extra_headers_are_sent_but_never_replace_the_key_and_base_url_may_end_with_a_slash()
    {
        using var api = new MockApi(Always(NameOk));
        using var client = api.Client(o =>
        {
            o.BaseUrl = "  " + api.BaseUrl + "///  ";
            o.Headers["X-Trace"] = "abc";
            o.Headers["user-agent"] = "my-app/2.0";
            o.Headers["APIKEY"] = "stolen";
            o.Headers["content-type"] = "text/plain";
        });
        await client.GenderByNameAsync("Alex", "Valen");
        await client.VoiceAgeAsync(FileInput.FromBytes(Samples.Wav()));
        Recorded request = api.Requests[0];
        Assert.Equal("/v1/voice-gender-recognition/api/name", request.Path);
        Assert.Equal("abc", request.Header("X-Trace"));
        Assert.Equal("my-app/2.0", request.Header("User-Agent"));
        Assert.Equal("test-key", request.Header("apiKey"));
        Assert.Equal("application/json", request.Header("Content-Type"));
        Assert.Equal("test-key", api.Requests[1].Header("apiKey"));
        Assert.StartsWith("multipart/form-data; boundary=", api.Requests[1].Header("Content-Type"));
    }

    [Fact]
    public async Task Redirects_are_not_followed()
    {
        using var api = new MockApi((_, _) => new Reply(Status: 302, Text: "", Headers: new() { ["Location"] = "https://example.com/elsewhere" }));
        using var client = api.Client();
        var error = await Assert.ThrowsAsync<ApiException>(() => client.GenderByNameAsync("Alex", "Valen"));
        Assert.Equal(302, error.StatusCode);
        Assert.Equal("The API redirected to https://example.com/elsewhere. Check BaseUrl.", error.Message);
        Assert.Single(api.Requests);
    }

    [Fact]
    public async Task An_injected_http_client_is_used_and_left_open()
    {
        var handler = new CapturingHandler();
        using var http = new HttpClient(handler);
        using (var client = new GenderRecognitionClient(new GenderRecognitionClientOptions { ApiKey = "injected", HttpClient = http }))
        {
            GenderByNameResult result = await client.GenderByNameAsync("Alex", "Valen");
            Assert.Equal("Female", result.Gender);
        }
        Assert.Equal("https://api.genderrecognition.com/v1/voice-gender-recognition/api/name", handler.Url);
        Assert.Equal("injected", handler.ApiKey);
        Assert.Equal("{\"firstName\":\"Alex\",\"lastName\":\"Valen\"}", handler.Body);
        // Disposing the SDK client did not dispose the HttpClient that was passed in.
        using HttpResponseMessage again = await http.GetAsync("https://api.genderrecognition.com/anything");
        Assert.Equal(2, handler.Calls);
    }

    private sealed class CapturingHandler : HttpMessageHandler
    {
        public string? Url { get; private set; }

        public string? ApiKey { get; private set; }

        public string? Body { get; private set; }

        public int Calls { get; private set; }

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            Calls++;
            if (request.Content != null)
            {
                Url = request.RequestUri!.AbsoluteUri;
                ApiKey = request.Headers.GetValues("apiKey").Single();
                Body = await request.Content.ReadAsStringAsync(cancellationToken);
            }
            return new HttpResponseMessage(System.Net.HttpStatusCode.OK)
            {
                Content = new StringContent("{\"success\":true,\"gender\":\"Female\"}", Encoding.UTF8, "application/json"),
            };
        }
    }
}
