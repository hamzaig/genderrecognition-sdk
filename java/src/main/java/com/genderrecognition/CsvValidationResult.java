package com.genderrecognition;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Result of {@link GenderRecognition#validateCsv(FileInput)}. */
public final class CsvValidationResult extends ApiResult {
    private final CsvInfo csvInfo;
    private final UserInfo userInfo;

    CsvValidationResult(Map<String, Object> fields) {
        super(fields);
        this.csvInfo = new CsvInfo(Json.map(fields.get("csvInfo")));
        this.userInfo = new UserInfo(Json.map(fields.get("userInfo")));
    }

    /**
     * What the file holds.
     *
     * @return the {@code csvInfo} object
     */
    public CsvInfo getCsvInfo() {
        return csvInfo;
    }

    /**
     * What the key can process.
     *
     * @return the {@code userInfo} object
     */
    public UserInfo getUserInfo() {
        return userInfo;
    }

    /** What the file holds. */
    public static final class CsvInfo {
        private final Map<String, Object> fields;
        private final List<String> headers;
        private final List<Map<String, String>> sampleData;

        CsvInfo(Map<String, Object> fields) {
            this.fields = fields;
            this.headers = Json.strings(fields.get("headers"));
            List<Map<String, String>> rows = new ArrayList<>();
            for (Map<String, Object> row : Json.maps(fields.get("sampleData"))) {
                Map<String, String> cells = new LinkedHashMap<>();
                for (Map.Entry<String, Object> cell : row.entrySet()) {
                    cells.put(cell.getKey(), cell.getValue() == null ? null : String.valueOf(cell.getValue()));
                }
                rows.add(Collections.unmodifiableMap(cells));
            }
            this.sampleData = Collections.unmodifiableList(rows);
        }

        /**
         * Data rows, header excluded.
         *
         * @return the {@code rowCount} field
         */
        public int getRowCount() {
            return Json.integerOr0(fields, "rowCount");
        }

        /**
         * The column names.
         *
         * @return an unmodifiable list
         */
        public List<String> getHeaders() {
            return headers;
        }

        /**
         * Up to the first five data rows, by column name.
         *
         * @return an unmodifiable list
         */
        public List<Map<String, String>> getSampleData() {
            return sampleData;
        }

        /**
         * This object as the API sent it.
         *
         * @return an unmodifiable map
         */
        public Map<String, Object> toMap() {
            return fields;
        }
    }

    /** What the key can process. */
    public static final class UserInfo {
        private final Map<String, Object> fields;

        UserInfo(Map<String, Object> fields) {
            this.fields = fields;
        }

        /**
         * Credits left on the key.
         *
         * @return the {@code remainingRequests} field
         */
        public int getRemainingRequests() {
            return Json.integerOr0(fields, "remainingRequests");
        }

        /**
         * Always {@code true} here: a file with too many rows is a {@link QuotaExceededException} instead.
         *
         * @return the {@code canProcess} field
         */
        public boolean isCanProcess() {
            return Json.bool(fields, "canProcess");
        }

        /**
         * This object as the API sent it.
         *
         * @return an unmodifiable map
         */
        public Map<String, Object> toMap() {
            return fields;
        }
    }
}
