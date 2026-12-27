// Package genderrecognition is the official Go client for the
// GenderRecognition.com API (https://www.genderrecognition.com/docs).
//
// It covers the name APIs (gender, age, ethnicity, language), the voice APIs
// (gender, age, emotion, deepfake detection, audio quality, speaker
// verification), the image APIs (gender, age) and CSV processing for lists of
// names. It uses the standard library only.
//
//	client, err := genderrecognition.NewClient() // reads GENDERRECOGNITION_API_KEY
//	if err != nil {
//		log.Fatal(err)
//	}
//	result, err := client.GenderByName(ctx, genderrecognition.Name{FirstName: "Alex", LastName: "Morgan"})
//
// Results are model estimates, not facts about a person. A name, a voice or a
// photo cannot establish anyone's gender identity, legal age or ethnicity.
//
// Every call spends credits from the key: 1 for a name call, 5 for a voice or
// image call, 10 for gender by voice with model v3, 0 for CSV validation and
// Account, and 1 per row for CSV processing.
package genderrecognition
