package com.genderrecognition;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;

/** Result of {@link GenderRecognition#processCsv(FileInput)}. Every value in a row is an estimate. */
public final class CsvProcessResult extends ApiResult {
    private final List<Row> data;
    private final Summary summary;

    CsvProcessResult(Map<String, Object> fields) {
        super(fields);
        List<Row> rows = new ArrayList<>();
        for (Map<String, Object> row : Json.maps(fields.get("data"))) rows.add(new Row(row));
        this.data = Collections.unmodifiableList(rows);
        this.summary = new Summary(Json.map(fields.get("summary")));
    }

    /**
     * The rows of the input, each with its estimates.
     *
     * @return an unmodifiable list
     */
    public List<Row> getData() {
        return data;
    }

    /**
     * Totals for the file.
     *
     * @return the {@code summary} object
     */
    public Summary getSummary() {
        return summary;
    }

    /** A row of the input, with its own column names, plus the estimates. */
    public static final class Row {
        private final Map<String, Object> fields;

        Row(Map<String, Object> fields) {
            this.fields = fields;
        }

        /**
         * The first name, from the {@code firstName} or {@code first_name} column.
         *
         * @return the first name, or {@code null}
         */
        public String getFirstName() {
            String value = Json.string(fields, "firstName");
            return value != null ? value : Json.string(fields, "first_name");
        }

        /**
         * The last name, from the {@code lastName} or {@code last_name} column.
         *
         * @return the last name, or {@code null}
         */
        public String getLastName() {
            String value = Json.string(fields, "lastName");
            return value != null ? value : Json.string(fields, "last_name");
        }

        /**
         * Set when the row could not be processed; the estimates are then {@code null}.
         *
         * @return the {@code error} field, or {@code null}
         */
        public String getError() {
            return Json.string(fields, "error");
        }

        /**
         * The gender estimate.
         *
         * @return the {@code gender} field, or {@code null}
         */
        public String getGender() {
            return Json.string(fields, "gender");
        }

        /**
         * Score of the gender estimate.
         *
         * @return the {@code genderProbability} field, or {@code null}
         */
        public Double getGenderProbability() {
            return Json.number(fields, "genderProbability");
        }

        /**
         * The age estimate.
         *
         * @return the {@code age} field, or {@code null}
         */
        public Double getAge() {
            return Json.number(fields, "age");
        }

        /**
         * Score of the age estimate.
         *
         * @return the {@code ageProbability} field, or {@code null}
         */
        public Double getAgeProbability() {
            return Json.number(fields, "ageProbability");
        }

        /**
         * The ethnicity estimate.
         *
         * @return the {@code ethnicity} field, or {@code null}
         */
        public String getEthnicity() {
            return Json.string(fields, "ethnicity");
        }

        /**
         * Score of the ethnicity estimate.
         *
         * @return the {@code ethnicityProbability} field, or {@code null}
         */
        public Double getEthnicityProbability() {
            return Json.number(fields, "ethnicityProbability");
        }

        /**
         * The language estimate.
         *
         * @return the {@code language} field, or {@code null}
         */
        public String getLanguage() {
            return Json.string(fields, "language");
        }

        /**
         * Score of the language estimate.
         *
         * @return the {@code languageProbability} field, or {@code null}
         */
        public Double getLanguageProbability() {
            return Json.number(fields, "languageProbability");
        }

        /**
         * Any column of the row, including the input's own columns.
         *
         * @param column the column name
         * @return the value, or {@code null}
         */
        public Object get(String column) {
            return fields.get(column);
        }

        /**
         * The row as the API sent it.
         *
         * @return an unmodifiable map
         */
        public Map<String, Object> toMap() {
            return fields;
        }
    }

    /** Totals for the file. */
    public static final class Summary {
        private final Map<String, Object> fields;

        Summary(Map<String, Object> fields) {
            this.fields = fields;
        }

        /**
         * Rows in the file.
         *
         * @return the {@code totalRows} field
         */
        public int getTotalRows() {
            return Json.integerOr0(fields, "totalRows");
        }

        /**
         * Rows that were processed.
         *
         * @return the {@code processedRows} field
         */
        public int getProcessedRows() {
            return Json.integerOr0(fields, "processedRows");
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
         * This object as the API sent it.
         *
         * @return an unmodifiable map
         */
        public Map<String, Object> toMap() {
            return fields;
        }
    }
}
