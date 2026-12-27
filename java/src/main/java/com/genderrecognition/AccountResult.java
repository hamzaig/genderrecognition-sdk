package com.genderrecognition;

import java.util.Map;

/** Result of {@link GenderRecognition#account()}: {@link #getRemainingRequests()} is the credits left on the key. */
public final class AccountResult extends ApiResult {
    AccountResult(Map<String, Object> fields) {
        super(fields);
    }
}
