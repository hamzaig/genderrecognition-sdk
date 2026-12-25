package genderrecognition_test

import (
	"context"
	"errors"
	"fmt"
	"log"
	"os"
	"time"

	genderrecognition "github.com/hamzaig/genderrecognition-sdk/go"
)

func Example() {
	client, err := genderrecognition.NewClient() // reads GENDERRECOGNITION_API_KEY
	if err != nil {
		log.Fatal(err)
	}
	result, err := client.GenderByName(context.Background(), genderrecognition.Name{FirstName: "Alex", LastName: "Morgan"})
	if err != nil {
		log.Fatal(err)
	}
	fmt.Println(result.Gender, result.Confidence)
}

func ExampleClient_GenderByVoice() {
	client, err := genderrecognition.NewClient(genderrecognition.WithAPIKey(os.Getenv("GENDERRECOGNITION_API_KEY")))
	if err != nil {
		log.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	result, err := client.GenderByVoice(ctx, genderrecognition.FileFromPath("call.wav"),
		genderrecognition.WithVoiceModel(genderrecognition.VoiceModelV3))
	var quota *genderrecognition.QuotaExceededError
	if errors.As(err, &quota) {
		log.Fatal(quota.Message)
	} else if err != nil {
		log.Fatal(err)
	}
	fmt.Println(result.Gender)
}
