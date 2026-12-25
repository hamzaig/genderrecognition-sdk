import type {
	IAuthenticateGeneric,
	Icon,
	ICredentialTestRequest,
	ICredentialType,
	INodeProperties,
} from 'n8n-workflow';

export class GenderRecognitionApi implements ICredentialType {
	name = 'genderRecognitionApi';

	displayName = 'GenderRecognition API';

	icon: Icon = { light: 'file:../icons/genderrecognition.svg', dark: 'file:../icons/genderrecognition.dark.svg' };

	documentationUrl = 'https://www.genderrecognition.com/docs/api-key';

	properties: INodeProperties[] = [
		{
			displayName: 'API Key',
			name: 'apiKey',
			type: 'string',
			typeOptions: { password: true },
			default: '',
			required: true,
			description: 'Create a key at https://www.genderrecognition.com/key',
		},
	];

	authenticate: IAuthenticateGeneric = {
		type: 'generic',
		properties: {
			headers: {
				apiKey: '={{$credentials.apiKey}}',
			},
		},
	};

	// The test is one name lookup (1 credit): a valid key answers 200, a wrong key 401.
	test: ICredentialTestRequest = {
		request: {
			baseURL: 'https://api.genderrecognition.com',
			url: '/v1/voice-gender-recognition/api/name',
			method: 'POST',
			body: { firstName: 'Alex' },
			json: true,
		},
	};
}
