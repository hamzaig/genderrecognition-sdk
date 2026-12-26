import {
	NodeApiError,
	NodeConnectionTypes,
	NodeOperationError,
	type IDataObject,
	type IExecuteFunctions,
	type IHttpRequestOptions,
	type INodeExecutionData,
	type INodeProperties,
	type INodeType,
	type INodeTypeDescription,
	type JsonObject,
} from 'n8n-workflow';

const BASE_URL = 'https://api.genderrecognition.com';

// Operation value → API path. Name calls send JSON; file calls send multipart form data.
const NAME_PATHS: Record<string, string> = {
	gender: '/v1/voice-gender-recognition/api/name',
	age: '/v1/voice-gender-recognition/api/age',
	ethnicity: '/v1/voice-gender-recognition/api/ethnicity',
	language: '/v1/voice-gender-recognition/api/language',
};

const VOICE_PATHS: Record<string, string> = {
	gender: '/v1/voice-gender-recognition/api',
	genderV2: '/v1/voice-gender-recognition/api/v2',
	genderV3: '/v1/voice-gender-recognition/api/v3',
	genderFromUrl: '/v1/voice-gender-recognition/api/url',
	age: '/v1/voice-age/api',
	deepfake: '/v1/deep-voice-fake/api',
	emotion: '/v1/speech-emotion/api',
	audioQuality: '/v1/audio/quality/api',
	speakerVerification: '/v1/speaker-verification/api',
};

const IMAGE_PATHS: Record<string, string> = {
	gender: '/v1/image-gender/api',
	age: '/v1/image-gender/api/age',
};

const properties: INodeProperties[] = [
	{
		displayName: 'Resource',
		name: 'resource',
		type: 'options',
		noDataExpression: true,
		options: [
			{ name: 'Image', value: 'image' },
			{ name: 'Name', value: 'name' },
			{ name: 'Voice', value: 'voice' },
		],
		default: 'name',
	},
	{
		displayName: 'Operation',
		name: 'operation',
		type: 'options',
		noDataExpression: true,
		displayOptions: { show: { resource: ['name'] } },
		options: [
			{ name: 'Get Age', value: 'age', action: 'Get the likely age for a name', description: 'Estimate the likely age of a person with this name (1 credit)' },
			{ name: 'Get Ethnicity', value: 'ethnicity', action: 'Get the likely ethnicity for a name', description: 'Estimate the likely ethnicity for this name (1 credit)' },
			{ name: 'Get Gender', value: 'gender', action: 'Get the likely gender for a name', description: 'Predict the likely gender of a name (1 credit)' },
			{ name: 'Get Language', value: 'language', action: 'Get the likely language for a name', description: 'Estimate the language a name comes from (1 credit)' },
		],
		default: 'gender',
	},
	{
		displayName: 'Operation',
		name: 'operation',
		type: 'options',
		noDataExpression: true,
		displayOptions: { show: { resource: ['voice'] } },
		options: [
			{ name: 'Check Audio Quality', value: 'audioQuality', action: 'Check the quality of an audio file', description: 'Measure noise, clipping and loudness of a recording (5 credits)' },
			{ name: 'Detect Deepfake', value: 'deepfake', action: 'Detect an AI generated voice', description: 'Check whether a voice is real or AI-generated (5 credits)' },
			{ name: 'Get Age', value: 'age', action: 'Get the age group of a voice', description: 'Estimate the age group of the speaker (5 credits)' },
			{ name: 'Get Emotion', value: 'emotion', action: 'Get the emotion of a voice', description: 'Detect the emotion in speech (5 credits)' },
			{ name: 'Get Gender', value: 'gender', action: 'Get the gender of a voice', description: 'Detect the speaker gender from an audio file (5 credits)' },
			{ name: 'Get Gender (V2, Whole Clip)', value: 'genderV2', action: 'Get the gender of a voice with the v2 model', description: 'Detect the speaker gender over the whole clip (5 credits)' },
			{ name: 'Get Gender (V3, Speaker Aware)', value: 'genderV3', action: 'Get the gender of the main speaker in a recording', description: 'Detect the gender of the main speaker in a call or interview (10 credits)' },
			{ name: 'Get Gender From URL', value: 'genderFromUrl', action: 'Get the gender of a voice from a URL', description: 'Detect the speaker gender from audio at a public URL (5 credits)' },
			{ name: 'Verify Speaker', value: 'speakerVerification', action: 'Compare two voices', description: 'Check whether two recordings are the same speaker (5 credits)' },
		],
		default: 'gender',
	},
	{
		displayName: 'Operation',
		name: 'operation',
		type: 'options',
		noDataExpression: true,
		displayOptions: { show: { resource: ['image'] } },
		options: [
			{ name: 'Get Age', value: 'age', action: 'Get the age from a face photo', description: 'Estimate age from a face photo (5 credits)' },
			{ name: 'Get Gender', value: 'gender', action: 'Get the gender from a face photo', description: 'Detect gender from a face photo (5 credits)' },
		],
		default: 'gender',
	},
	{
		displayName: 'First Name',
		name: 'firstName',
		type: 'string',
		required: true,
		default: '',
		placeholder: 'e.g. Alex',
		displayOptions: { show: { resource: ['name'] } },
	},
	{
		displayName: 'Last Name',
		name: 'lastName',
		type: 'string',
		default: '',
		placeholder: 'e.g. Morgan',
		description: 'Optional. A last name can make the result more accurate.',
		displayOptions: { show: { resource: ['name'], operation: ['gender'] } },
	},
	{
		displayName: 'Last Name',
		name: 'lastName',
		type: 'string',
		required: true,
		default: '',
		placeholder: 'e.g. Morgan',
		displayOptions: { show: { resource: ['name'], operation: ['age', 'ethnicity', 'language'] } },
	},
	{
		displayName: 'Audio URL',
		name: 'url',
		type: 'string',
		required: true,
		default: '',
		placeholder: 'e.g. https://example.com/recording.wav',
		description: 'A public link to the audio file',
		displayOptions: { show: { resource: ['voice'], operation: ['genderFromUrl'] } },
	},
	{
		displayName: 'Input Binary Field',
		name: 'binaryPropertyName',
		type: 'string',
		required: true,
		default: 'data',
		hint: 'The name of the input binary field that holds the file',
		displayOptions: {
			show: { resource: ['voice', 'image'] },
			hide: { operation: ['genderFromUrl', 'speakerVerification'] },
		},
	},
	{
		displayName: 'Reference Binary Field',
		name: 'referenceBinaryPropertyName',
		type: 'string',
		required: true,
		default: 'reference',
		hint: 'The name of the input binary field that holds the reference recording',
		displayOptions: { show: { resource: ['voice'], operation: ['speakerVerification'] } },
	},
	{
		displayName: 'Candidate Binary Field',
		name: 'candidateBinaryPropertyName',
		type: 'string',
		required: true,
		default: 'candidate',
		hint: 'The name of the input binary field that holds the recording to compare',
		displayOptions: { show: { resource: ['voice'], operation: ['speakerVerification'] } },
	},
];

export class GenderRecognition implements INodeType {
	description: INodeTypeDescription = {
		displayName: 'GenderRecognition',
		name: 'genderRecognition',
		icon: { light: 'file:../../icons/genderrecognition.svg', dark: 'file:../../icons/genderrecognition.dark.svg' },
		group: ['transform'],
		version: 1,
		subtitle: '={{$parameter["operation"] + ": " + $parameter["resource"]}}',
		description: 'Gender, age, emotion and deepfake checks from names, voices and face photos',
		defaults: { name: 'GenderRecognition' },
		usableAsTool: true,
		inputs: [NodeConnectionTypes.Main],
		outputs: [NodeConnectionTypes.Main],
		credentials: [{ name: 'genderRecognitionApi', required: true }],
		properties,
	};

	async execute(this: IExecuteFunctions): Promise<INodeExecutionData[][]> {
		const items = this.getInputData();
		const results: INodeExecutionData[] = [];

		for (let i = 0; i < items.length; i++) {
			const resource = this.getNodeParameter('resource', i) as string;
			const operation = this.getNodeParameter('operation', i) as string;
			const paths = resource === 'name' ? NAME_PATHS : resource === 'voice' ? VOICE_PATHS : IMAGE_PATHS;
			const path = paths[operation];
			if (!path) {
				throw new NodeOperationError(this.getNode(), `Unknown operation "${operation}" for "${resource}"`, { itemIndex: i });
			}

			try {

				const request: IHttpRequestOptions = { method: 'POST', url: `${BASE_URL}${path}`, json: true };

				if (resource === 'name') {
					const body: IDataObject = { firstName: this.getNodeParameter('firstName', i) as string };
					const lastName = this.getNodeParameter('lastName', i, '') as string;
					if (lastName) body.lastName = lastName;
					request.body = body;
				} else if (operation === 'genderFromUrl') {
					request.body = { url: this.getNodeParameter('url', i) as string };
				} else {
					// form field → name of the input binary field that holds its file
					const fields: Record<string, string> =
						operation === 'speakerVerification'
							? {
									reference: this.getNodeParameter('referenceBinaryPropertyName', i) as string,
									candidate: this.getNodeParameter('candidateBinaryPropertyName', i) as string,
								}
							: { file: this.getNodeParameter('binaryPropertyName', i) as string };
					const form = new FormData();
					for (const [field, binaryField] of Object.entries(fields)) {
						const meta = this.helpers.assertBinaryData(i, binaryField);
						const buffer = await this.helpers.getBinaryDataBuffer(i, binaryField);
						form.append(field, new Blob([buffer], { type: meta.mimeType }), meta.fileName ?? field);
					}
					request.body = form;
					request.json = false;
				}

				let response = await this.helpers.httpRequestWithAuthentication.call(this, 'genderRecognitionApi', request);
				if (typeof response === 'string') {
					try {
						response = JSON.parse(response);
					} catch {
						response = { body: response };
					}
				}
				results.push({ json: response as IDataObject, pairedItem: { item: i } });
			} catch (error) {
				if (this.continueOnFail()) {
					results.push({ json: { error: (error as Error).message }, pairedItem: { item: i } });
					continue;
				}
				throw new NodeApiError(this.getNode(), error as JsonObject, { itemIndex: i });
			}
		}

		return [results];
	}
}
