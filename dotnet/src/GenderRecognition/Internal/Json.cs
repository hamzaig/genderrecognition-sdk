using System;
using System.Globalization;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace GenderRecognition.Internal
{
    internal static class Json
    {
        internal static readonly JsonSerializerOptions Options = Create();

        private static JsonSerializerOptions Create()
        {
            var options = new JsonSerializerOptions
            {
                NumberHandling = JsonNumberHandling.AllowReadingFromString,
            };
            options.Converters.Add(new WholeNumberConverter<int>(value => checked((int)value)));
            options.Converters.Add(new WholeNumberConverter<long>(value => value));
            return options;
        }

        // Reads 16000, 16000.0 and "16000" as the same whole number.
        private sealed class WholeNumberConverter<T> : JsonConverter<T>
            where T : struct
        {
            private readonly Func<long, T> _convert;

            internal WholeNumberConverter(Func<long, T> convert)
            {
                _convert = convert;
            }

            public override T Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
            {
                try
                {
                    if (reader.TokenType == JsonTokenType.Number)
                    {
                        if (reader.TryGetInt64(out long whole)) return _convert(whole);
                        double number = reader.GetDouble();
                        if (Math.Floor(number) == number && Math.Abs(number) < 9e15) return _convert((long)number);
                    }
                    else if (reader.TokenType == JsonTokenType.String
                        && double.TryParse(reader.GetString(), NumberStyles.Float, CultureInfo.InvariantCulture, out double parsed)
                        && Math.Floor(parsed) == parsed && Math.Abs(parsed) < 9e15)
                    {
                        return _convert((long)parsed);
                    }
                }
                catch (OverflowException)
                {
                }
                throw new JsonException("Expected a whole number.");
            }

            public override void Write(Utf8JsonWriter writer, T value, JsonSerializerOptions options)
            {
                writer.WriteNumberValue(Convert.ToInt64(value, CultureInfo.InvariantCulture));
            }
        }
    }
}
