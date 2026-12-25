# frozen_string_literal: true

require_relative "lib/genderrecognition/version"

Gem::Specification.new do |spec|
  spec.name = "genderrecognition"
  spec.version = GenderRecognition::VERSION
  spec.authors = ["MoonSys LTD"]
  spec.summary = "Official Ruby client for the GenderRecognition.com API."
  spec.description = "Client for the GenderRecognition.com API: gender, age, ethnicity and language estimates from names, " \
                     "voice analysis (gender, age, emotion, deepfake detection, audio quality, speaker verification), " \
                     "gender and age estimates from photos, and CSV processing for lists of names. No dependencies."
  spec.homepage = "https://www.genderrecognition.com/docs"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.3"

  spec.metadata = {
    "source_code_uri" => "https://github.com/hamzaig/genderrecognition-sdk/tree/main/ruby",
    "changelog_uri" => "https://github.com/hamzaig/genderrecognition-sdk/blob/main/ruby/CHANGELOG.md",
    "bug_tracker_uri" => "https://github.com/hamzaig/genderrecognition-sdk/issues",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir.chdir(__dir__) { Dir["lib/**/*.rb"].sort + %w[README.md CHANGELOG.md LICENSE] }
  spec.require_paths = ["lib"]
end
