# Postman collection for the GenderRecognition.com API

`GenderRecognition.postman_collection.json` has one request for each of the 17 API endpoints, grouped into Name, CSV, Voice and Image folders, plus an Account request that checks the key and the balance.

## Use it

The quickest way is to fork it from the public Postman workspace: https://www.postman.com/hamzaig-3995145/genderrecognition-com-api

Or import the file yourself:

1. In Postman choose **Import** and paste this link:
   `https://raw.githubusercontent.com/hamzaig/genderrecognition-sdk/main/postman/GenderRecognition.postman_collection.json`
2. Create a free API key at https://www.genderrecognition.com/key (300 free credits, no card).
3. Open the collection's **Variables** tab and paste the key as the current value of `apiKey`.
4. Open a request and press **Send**. For file requests, choose a file in the **Body** tab first.

Each request's description says how many credits it uses and links to its reference page in the [docs](https://www.genderrecognition.com/docs).
