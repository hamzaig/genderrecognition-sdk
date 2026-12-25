package com.genderrecognition;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.DeserializationFeature;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** JSON reading and writing, and lenient access to the parsed values. */
final class Json {
    private static final ObjectMapper MAPPER = new ObjectMapper().enable(DeserializationFeature.FAIL_ON_TRAILING_TOKENS);

    private Json() {}

    /** Parses JSON into unmodifiable maps, lists and simple values. */
    static Object parse(String text) throws JsonProcessingException {
        return freeze(MAPPER.readValue(text, Object.class));
    }

    static String write(Object value) {
        try {
            return MAPPER.writeValueAsString(value);
        } catch (JsonProcessingException error) {
            throw new IllegalArgumentException("The request could not be written as JSON.", error);
        }
    }

    private static Object freeze(Object value) {
        if (value instanceof Map) {
            Map<String, Object> out = new LinkedHashMap<>();
            for (Map.Entry<?, ?> entry : ((Map<?, ?>) value).entrySet()) {
                out.put(String.valueOf(entry.getKey()), freeze(entry.getValue()));
            }
            return Collections.unmodifiableMap(out);
        }
        if (value instanceof List) {
            List<Object> out = new ArrayList<>();
            for (Object item : (List<?>) value) out.add(freeze(item));
            return Collections.unmodifiableList(out);
        }
        return value;
    }

    /** The value as a JSON object, or an empty map when it is anything else. */
    @SuppressWarnings("unchecked")
    static Map<String, Object> map(Object value) {
        return value instanceof Map ? (Map<String, Object>) value : Collections.emptyMap();
    }

    static String string(Map<String, Object> fields, String name) {
        Object value = fields.get(name);
        return value instanceof String ? (String) value : null;
    }

    static Double number(Map<String, Object> fields, String name) {
        Object value = fields.get(name);
        return value instanceof Number ? Double.valueOf(((Number) value).doubleValue()) : null;
    }

    static double numberOr0(Map<String, Object> fields, String name) {
        Object value = fields.get(name);
        return value instanceof Number ? ((Number) value).doubleValue() : 0;
    }

    static Integer integer(Map<String, Object> fields, String name) {
        Object value = fields.get(name);
        return value instanceof Number ? Integer.valueOf(((Number) value).intValue()) : null;
    }

    static int integerOr0(Map<String, Object> fields, String name) {
        Object value = fields.get(name);
        return value instanceof Number ? ((Number) value).intValue() : 0;
    }

    static boolean bool(Map<String, Object> fields, String name) {
        return Boolean.TRUE.equals(fields.get(name));
    }

    /** A JSON object of numbers, for example probabilities. Other values are left out. */
    static Map<String, Double> numbers(Object value) {
        Map<String, Double> out = new LinkedHashMap<>();
        for (Map.Entry<String, Object> entry : map(value).entrySet()) {
            if (entry.getValue() instanceof Number) out.put(entry.getKey(), ((Number) entry.getValue()).doubleValue());
        }
        return Collections.unmodifiableMap(out);
    }

    /** A JSON array of objects. Other items are left out. */
    static List<Map<String, Object>> maps(Object value) {
        List<Map<String, Object>> out = new ArrayList<>();
        if (value instanceof List) {
            for (Object item : (List<?>) value) {
                if (item instanceof Map) out.add(map(item));
            }
        }
        return Collections.unmodifiableList(out);
    }

    /** A JSON array of strings. Other items are left out. */
    static List<String> strings(Object value) {
        List<String> out = new ArrayList<>();
        if (value instanceof List) {
            for (Object item : (List<?>) value) {
                if (item instanceof String) out.add((String) item);
            }
        }
        return Collections.unmodifiableList(out);
    }
}
