'use strict';

const { postJson, postFiles } = require('./lib');

// The API takes a first name alone for gender; age, ethnicity and language need the last name too.
const nameFields = (lastNameRequired) => [
  { key: 'firstName', label: 'First Name', type: 'string', required: true, helpText: 'The first name to check, for example `Alex`.' },
  lastNameRequired
    ? { key: 'lastName', label: 'Last Name', type: 'string', required: true, helpText: 'The last name, for example `Morgan`.' }
    : { key: 'lastName', label: 'Last Name', type: 'string', required: false, helpText: 'Optional. A last name can make the result more accurate.' },
];

const audioField = (key = 'file', label = 'Audio File') => ({
  key,
  label,
  type: 'file',
  required: true,
  helpText: 'A file from an earlier step, or a public link to the recording (WAV, MP3, M4A, OGG, FLAC, AAC or WEBM).',
});

const imageField = {
  key: 'file',
  label: 'Image File',
  type: 'file',
  required: true,
  helpText: 'A file from an earlier step, or a public link to a photo with a face (JPG, PNG or WEBP).',
};

const creditsField = { key: 'remainingRequests', label: 'Credits Left', type: 'integer' };
const nameOutput = (key, label, type = 'string') => [
  { key: 'success', label: 'Success', type: 'boolean' },
  { key: 'name', label: 'Name', type: 'string' },
  { key, label, type },
  { key: 'confidence', label: 'Confidence (0-100)', type: 'number' },
  creditsField,
];

const byName = ({ key, noun, label, description, path, outputKey, outputLabel, outputType, sampleValue, confidence }) => ({
  key,
  noun,
  display: { label, description },
  operation: {
    inputFields: nameFields(key !== 'name_gender'),
    perform: (z, bundle) => {
      const body = { firstName: bundle.inputData.firstName };
      if (bundle.inputData.lastName) body.lastName = bundle.inputData.lastName;
      return postJson(z, path, body);
    },
    sample: { success: true, name: 'Alex Valen', [outputKey]: sampleValue, confidence, remainingRequests: 299 },
    outputFields: nameOutput(outputKey, outputLabel, outputType),
  },
});

const byFile = ({ key, noun, label, description, path, inputFields, files = { file: 'file' }, fallbackName, sample, outputFields }) => ({
  key,
  noun,
  display: { label, description },
  operation: {
    inputFields,
    perform: (z, bundle) => postFiles(z, bundle, typeof path === 'function' ? path(bundle) : path, files, fallbackName),
    sample,
    outputFields: [{ key: 'success', label: 'Success', type: 'boolean' }, ...outputFields, creditsField],
  },
});

const VOICE_GENDER_PATHS = {
  standard: '/v1/voice-gender-recognition/api',
  v2: '/v1/voice-gender-recognition/api/v2',
  v3: '/v1/voice-gender-recognition/api/v3',
};

module.exports = [
  byName({
    key: 'name_gender', noun: 'Name Gender', label: 'Get Gender by Name',
    description: 'Predicts the likely gender of a first name. Uses 1 credit.',
    path: '/v1/voice-gender-recognition/api/name',
    outputKey: 'gender', outputLabel: 'Gender', sampleValue: 'Unisex', confidence: 85,
  }),
  byName({
    key: 'name_age', noun: 'Name Age', label: 'Get Age by Name',
    description: 'Estimates the likely age of a person with a given name. Uses 1 credit.',
    path: '/v1/voice-gender-recognition/api/age',
    outputKey: 'age', outputLabel: 'Age', outputType: 'integer', sampleValue: 28, confidence: 75,
  }),
  byName({
    key: 'name_ethnicity', noun: 'Name Ethnicity', label: 'Get Ethnicity by Name',
    description: 'Estimates the likely ethnicity for a name. Uses 1 credit.',
    path: '/v1/voice-gender-recognition/api/ethnicity',
    outputKey: 'ethnicity', outputLabel: 'Ethnicity', sampleValue: 'American', confidence: 80,
  }),
  byName({
    key: 'name_language', noun: 'Name Language', label: 'Get Language by Name',
    description: 'Estimates the language a name comes from. Uses 1 credit.',
    path: '/v1/voice-gender-recognition/api/language',
    outputKey: 'language', outputLabel: 'Language', sampleValue: 'English', confidence: 90,
  }),
  byFile({
    key: 'voice_gender', noun: 'Voice Gender', label: 'Get Gender by Voice',
    description: 'Detects the gender of the speaker in an audio recording. Uses 5 credits (10 with the speaker-aware model).',
    path: (bundle) => VOICE_GENDER_PATHS[bundle.inputData.model] || VOICE_GENDER_PATHS.standard,
    fallbackName: 'audio.wav',
    inputFields: [
      audioField(),
      {
        key: 'model', label: 'Model', type: 'string', required: false, default: 'standard',
        choices: { standard: 'Standard', v2: 'V2: whole clip', v3: 'V3: speaker aware, for calls and interviews (10 credits)' },
        helpText: 'Leave as Standard unless the recording has more than one speaker.',
      },
    ],
    sample: { success: true, gender: 'female', confidence: 92, remainingRequests: 295 },
    outputFields: [
      { key: 'gender', label: 'Gender', type: 'string' },
      { key: 'confidence', label: 'Confidence (0-100)', type: 'number' },
    ],
  }),
  byFile({
    key: 'voice_age', noun: 'Voice Age', label: 'Get Age by Voice',
    description: 'Estimates the age of the speaker in an audio recording. Uses 5 credits.',
    path: '/v1/voice-age/api', fallbackName: 'audio.wav', inputFields: [audioField()],
    sample: { success: true, estimated_age_years: 32, confidence: 86, probabilities: { male: 86, female: 9, child: 5 }, remainingRequests: 295 },
    outputFields: [
      { key: 'estimated_age_years', label: 'Estimated Age (Years)', type: 'integer' },
      { key: 'confidence', label: 'Confidence (0-100)', type: 'number' },
      { key: 'probabilities__male', label: 'Probability: Male', type: 'number' },
      { key: 'probabilities__female', label: 'Probability: Female', type: 'number' },
      { key: 'probabilities__child', label: 'Probability: Child', type: 'number' },
    ],
  }),
  byFile({
    key: 'voice_deepfake', noun: 'Deepfake Check', label: 'Detect Deepfake Voice',
    description: 'Checks whether a voice recording is real or AI-generated. Uses 5 credits.',
    path: '/v1/deep-voice-fake/api', fallbackName: 'audio.wav', inputFields: [audioField()],
    sample: { success: true, prediction: 'real', confidence: 94, probabilities: { real: 94, fake: 6 }, remainingRequests: 295 },
    outputFields: [
      { key: 'prediction', label: 'Prediction (Real or Fake)', type: 'string' },
      { key: 'confidence', label: 'Confidence (0-100)', type: 'number' },
      { key: 'probabilities__real', label: 'Probability: Real', type: 'number' },
      { key: 'probabilities__fake', label: 'Probability: Fake', type: 'number' },
    ],
  }),
  byFile({
    key: 'voice_emotion', noun: 'Speech Emotion', label: 'Get Emotion by Voice',
    description: 'Detects the emotion in a speech recording. Uses 5 credits.',
    path: '/v1/speech-emotion/api', fallbackName: 'audio.wav', inputFields: [audioField()],
    sample: {
      success: true, predicted_emotion: 'happy', confidence: 87,
      expressions: { angry: 2, disgusted: 1, fearful: 1, happy: 87, neutral: 6, other: 0, sad: 2, surprised: 1 },
      remainingRequests: 295,
    },
    outputFields: [
      { key: 'predicted_emotion', label: 'Emotion', type: 'string' },
      { key: 'confidence', label: 'Confidence (0-100)', type: 'number' },
    ],
  }),
  byFile({
    key: 'audio_quality', noun: 'Audio Quality Check', label: 'Check Audio Quality',
    description: 'Scores a recording and reports noise, volume and clipping. Uses 5 credits.',
    path: '/v1/audio/quality/api', fallbackName: 'audio.wav', inputFields: [audioField()],
    sample: {
      success: true, quality_score: 27, quality_label: 'poor', mos_score: 2.0723,
      speech: { detected: true, duration: 8.9, ratio: 91 },
      noise: { level: 'low', snr_db: 60 },
      volume: { too_quiet: false, rms_dbfs: -20.73 },
      clipping: { detected: false, ratio: 0 },
      audio: { duration: 9.76, sample_rate: 22050, channels: 1 },
      remainingRequests: 295,
    },
    outputFields: [
      { key: 'quality_score', label: 'Quality Score (0-100)', type: 'integer' },
      { key: 'quality_label', label: 'Quality Label', type: 'string' },
      { key: 'mos_score', label: 'MOS Score', type: 'number' },
      { key: 'speech__detected', label: 'Speech Detected', type: 'boolean' },
      { key: 'noise__level', label: 'Noise Level', type: 'string' },
      { key: 'volume__too_quiet', label: 'Too Quiet', type: 'boolean' },
      { key: 'clipping__detected', label: 'Clipping Detected', type: 'boolean' },
    ],
  }),
  byFile({
    key: 'speaker_verification', noun: 'Speaker Verification', label: 'Verify Speaker',
    description: 'Compares two recordings and says whether they are the same speaker. Uses 5 credits.',
    path: '/v1/speaker-verification/api', fallbackName: 'audio.wav',
    files: { reference: 'reference', candidate: 'candidate' },
    inputFields: [audioField('reference', 'Reference Audio'), audioField('candidate', 'Audio to Compare')],
    sample: {
      success: true, same_speaker: true, similarity: 87, threshold: 70,
      reference_audio: { duration: 4.8, sample_rate: 16000 },
      candidate_audio: { duration: 5.1, sample_rate: 16000 },
      remainingRequests: 295,
    },
    outputFields: [
      { key: 'same_speaker', label: 'Same Speaker', type: 'boolean' },
      { key: 'similarity', label: 'Similarity (0-100)', type: 'number' },
      { key: 'threshold', label: 'Threshold', type: 'integer' },
    ],
  }),
  byFile({
    key: 'image_gender', noun: 'Image Gender', label: 'Get Gender by Image',
    description: 'Detects the gender of each person in a photo. Uses 5 credits.',
    path: '/v1/image-gender/api', fallbackName: 'image.jpg', inputFields: [imageField],
    sample: { success: true, detections: [{ category: 'face', gender: 'female', probability: 99 }], remainingRequests: 295 },
    outputFields: [
      { key: 'detections[]category', label: 'Detection Category', type: 'string' },
      { key: 'detections[]gender', label: 'Detection Gender', type: 'string' },
      { key: 'detections[]probability', label: 'Detection Probability (0-100)', type: 'number' },
    ],
  }),
  byFile({
    key: 'image_age', noun: 'Image Age', label: 'Get Age by Image',
    description: 'Estimates the age of each face in a photo. Uses 5 credits.',
    path: '/v1/image-gender/api/age', fallbackName: 'image.jpg', inputFields: [imageField],
    sample: { success: true, detections: [{ age: 27.4, probability: 99 }], remainingRequests: 295 },
    outputFields: [
      { key: 'detections[]age', label: 'Detection Age', type: 'number' },
      { key: 'detections[]probability', label: 'Detection Probability (0-100)', type: 'number' },
    ],
  }),
];
