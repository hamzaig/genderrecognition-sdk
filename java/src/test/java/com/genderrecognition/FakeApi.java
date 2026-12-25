package com.genderrecognition;

import com.sun.net.httpserver.Headers;
import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** A local stand-in for the API. The handler returns a {@link Reply} for each request it receives. */
final class FakeApi implements AutoCloseable {
    interface Handler {
        Reply handle(Request request, int count) throws Exception;
    }

    static final class Request {
        final String method;
        final String path;
        final Headers headers;
        final byte[] body;

        Request(String method, String path, Headers headers, byte[] body) {
            this.method = method;
            this.path = path;
            this.headers = headers;
            this.body = body;
        }

        String header(String name) {
            return headers.getFirst(name);
        }

        String text() {
            return new String(body, StandardCharsets.UTF_8);
        }

        /** The parts of a multipart body, in order. */
        List<Part> parts() {
            String type = header("Content-Type");
            String boundary = "--" + type.substring(type.indexOf("boundary=") + 9);
            String raw = new String(body, StandardCharsets.ISO_8859_1);
            List<Part> parts = new ArrayList<>();
            String[] pieces = raw.split(java.util.regex.Pattern.quote(boundary));
            for (int i = 1; i < pieces.length; i += 1) {
                String piece = pieces[i];
                if (piece.startsWith("--")) break;
                int split = piece.indexOf("\r\n\r\n");
                String head = new String(piece.substring(2, split).getBytes(StandardCharsets.ISO_8859_1), StandardCharsets.UTF_8);
                String content = piece.substring(split + 4, piece.length() - 2);
                parts.add(new Part(head, content.getBytes(StandardCharsets.ISO_8859_1)));
            }
            return parts;
        }
    }

    static final class Part {
        final String name;
        final String filename;
        final String contentType;
        final byte[] data;

        Part(String head, byte[] data) {
            this.name = between(head, " name=\"");
            this.filename = between(head, " filename=\"");
            int type = head.indexOf("Content-Type: ");
            this.contentType = type < 0 ? null : head.substring(type + 14).split("\r\n")[0];
            this.data = data;
        }

        private static String between(String head, String start) {
            int from = head.indexOf(start);
            if (from < 0) return null;
            from += start.length();
            return head.substring(from, head.indexOf('"', from));
        }

        String text() {
            return new String(data, StandardCharsets.UTF_8);
        }
    }

    static final class Reply {
        int status = 200;
        String body = "";
        String contentType = "text/plain";
        final Map<String, String> headers = new LinkedHashMap<>();
        long delay;
        boolean drop;

        static Reply json(String json) {
            return json(200, json);
        }

        static Reply json(int status, String json) {
            Reply reply = new Reply();
            reply.status = status;
            reply.body = json;
            reply.contentType = "application/json";
            return reply;
        }

        static Reply text(int status, String text) {
            Reply reply = new Reply();
            reply.status = status;
            reply.body = text;
            return reply;
        }

        /** Closes the connection without an answer. */
        static Reply dropped() {
            Reply reply = new Reply();
            reply.drop = true;
            return reply;
        }

        Reply header(String name, String value) {
            headers.put(name, value);
            return this;
        }

        Reply after(long milliseconds) {
            this.delay = milliseconds;
            return this;
        }
    }

    final List<Request> requests = Collections.synchronizedList(new ArrayList<>());
    final String baseUrl;
    private final HttpServer server;
    private final ExecutorService executor = Executors.newCachedThreadPool();

    FakeApi() throws IOException {
        this((request, count) -> Reply.json("{\"success\":true}"));
    }

    FakeApi(Handler handler) throws IOException {
        server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.setExecutor(executor);
        server.createContext("/", exchange -> {
            try {
                Request request = new Request(exchange.getRequestMethod(), exchange.getRequestURI().toString(),
                        exchange.getRequestHeaders(), exchange.getRequestBody().readAllBytes());
                int count;
                synchronized (requests) {
                    requests.add(request);
                    count = requests.size();
                }
                Reply reply = handler.handle(request, count);
                if (reply.delay > 0) Thread.sleep(reply.delay);
                if (reply.drop) return;
                byte[] bytes = reply.body.getBytes(StandardCharsets.UTF_8);
                exchange.getResponseHeaders().set("Content-Type", reply.contentType);
                reply.headers.forEach(exchange.getResponseHeaders()::set);
                exchange.sendResponseHeaders(reply.status, bytes.length == 0 ? -1 : bytes.length);
                if (bytes.length > 0) {
                    try (OutputStream out = exchange.getResponseBody()) {
                        out.write(bytes);
                    }
                }
            } catch (Exception error) {
                // The client has gone away, as the timeout tests expect.
            } finally {
                exchange.close();
            }
        });
        server.start();
        baseUrl = "http://127.0.0.1:" + server.getAddress().getPort();
    }

    Request last() {
        return requests.get(requests.size() - 1);
    }

    GenderRecognition client() {
        return GenderRecognition.builder().apiKey("test-key").baseUrl(baseUrl).build();
    }

    @Override
    public void close() {
        server.stop(0);
        executor.shutdownNow();
    }

    /** A valid 16 kHz mono WAV file with a few silent samples. */
    static byte[] wavBytes() {
        byte[] bytes = new byte[52];
        put(bytes, 0, "RIFF");
        bytes[4] = 44;
        put(bytes, 8, "WAVE");
        put(bytes, 12, "fmt ");
        bytes[16] = 16;
        bytes[20] = 1;
        bytes[22] = 1;
        bytes[24] = (byte) 0x80;
        bytes[25] = 0x3e;
        bytes[29] = 0x7d;
        bytes[32] = 2;
        bytes[34] = 16;
        put(bytes, 36, "data");
        bytes[40] = 8;
        return bytes;
    }

    static final byte[] PNG = hex("89504e470d0a1a0a0000000d49484452");
    static final byte[] JPEG = hex("ffd8ffe000104a46494600010100");

    private static void put(byte[] target, int offset, String text) {
        byte[] bytes = text.getBytes(StandardCharsets.US_ASCII);
        System.arraycopy(bytes, 0, target, offset, bytes.length);
    }

    private static byte[] hex(String text) {
        byte[] out = new byte[text.length() / 2];
        for (int i = 0; i < out.length; i += 1) out[i] = (byte) Integer.parseInt(text.substring(i * 2, i * 2 + 2), 16);
        return out;
    }

    static boolean same(byte[] a, byte[] b) {
        return Arrays.equals(a, b);
    }
}
