# frozen_string_literal: true

require_relative "genderrecognition/version"
require_relative "genderrecognition/errors"
require_relative "genderrecognition/types"
require_relative "genderrecognition/files"
require_relative "genderrecognition/core"
require_relative "genderrecognition/client"

# The official Ruby client for the GenderRecognition.com API.
#
#   require "genderrecognition"
#
#   gvr = GenderRecognition::Client.new # reads GENDERRECOGNITION_API_KEY
#   result = gvr.gender_by_name("Alex", "Morgan")
#   puts result.gender, result.confidence
#
# Results are model estimates, not facts about a person.
module GenderRecognition
end
