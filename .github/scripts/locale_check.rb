# frozen_string_literal: true

# Checks that the locale files are in step across the supported languages (see CONTRIBUTING.md "画面の文言").
#
#   ruby .github/scripts/locale_check.rb              # check config/locales
#   ruby .github/scripts/locale_check.rb --self-test
#
# For every feature (config/locales/<feature>_<lang>.yml):
# 1. A file exists for each language in LANGUAGES, and its top-level key is that language.
# 2. Every language has the same keys (nested keys included, e.g. one/other).
# 3. Every value has the same placeholders (%{...}) in every language.
# 4. Quotes are straight ("), not typographic (« » „ " " ' ').
# 5. French: a colon, semicolon, question mark or exclamation mark is preceded by a no-break space (U+00A0), not a normal space.

require 'yaml'

module LocaleCheck
  LANGUAGES = %w[ja en fr de].freeze
  TYPOGRAPHIC_QUOTES = /[«»“”„‘’]/.freeze
  FRENCH_SPACE_BEFORE = / [:;?!]/.freeze

  module_function

  def flatten(hash, prefix = nil)
    hash.each_with_object({}) do |(key, value), result|
      name = prefix ? "#{prefix}.#{key}" : key.to_s
      if value.is_a?(Hash)
        result.merge!(flatten(value, name))
      else
        result[name] = value.to_s
      end
    end
  end

  def placeholders(text)
    text.scan(/%\{\w+\}/).sort
  end

  # files: { feature => { lang => { 'top' => top-level key, 'values' => flattened values } } }
  def check(files)
    errors = []
    files.keys.sort.each do |feature|
      by_lang = files[feature]
      LANGUAGES.each do |lang|
        data = by_lang[lang]
        if data.nil?
          errors << "#{feature}: #{feature}_#{lang}.yml is missing"
        elsif data['top'] != lang
          errors << "#{feature}_#{lang}.yml: the top-level key is #{data['top'].inspect}, not #{lang}"
        end
      end
      present = LANGUAGES.select { |lang| by_lang[lang] }
      next if present.empty?

      all_keys = present.map { |lang| by_lang[lang]['values'].keys }.flatten.uniq.sort
      all_keys.each do |key|
        missing = present.reject { |lang| by_lang[lang]['values'].key?(key) }
        errors << "#{feature}: #{key} is missing in #{missing.join(', ')}" unless missing.empty?
        found = present.select { |lang| by_lang[lang]['values'].key?(key) }
        shapes = found.map { |lang| placeholders(by_lang[lang]['values'][key]) }.uniq
        if shapes.size > 1
          detail = found.map { |lang| "#{lang} #{placeholders(by_lang[lang]['values'][key]).inspect}" }.join(', ')
          errors << "#{feature}: #{key} has different placeholders (#{detail})"
        end
      end
      present.each do |lang|
        by_lang[lang]['values'].each do |key, value|
          errors << "#{feature}_#{lang}.yml: #{key} has a typographic quote; use \"" if value =~ TYPOGRAPHIC_QUOTES
          if lang == 'fr' && value =~ FRENCH_SPACE_BEFORE
            errors << "#{feature}_fr.yml: #{key} has a normal space before : ; ? or !; use a no-break space (U+00A0)"
          end
        end
      end
    end
    errors
  end

  def load_dir(dir)
    files = {}
    Dir.glob(File.join(dir, '*.yml')).sort.each do |path|
      name = File.basename(path, '.yml')
      match = name.match(/\A(.+)_([a-z]{2}(?:-[A-Za-z]+)?)\z/)
      next unless match

      yaml = YAML.load_file(path)
      top = yaml.is_a?(Hash) ? yaml.keys.first.to_s : nil
      values = yaml.is_a?(Hash) && yaml.values.first.is_a?(Hash) ? flatten(yaml.values.first) : {}
      (files[match[1]] ||= {})[match[2]] = { 'top' => top, 'values' => values }
    end
    files
  end

  def self_test
    good = { 'a' => LANGUAGES.each_with_object({}) { |l, h| h[l] = { 'top' => l, 'values' => { 'x' => "#{l} %{n}" } } } }
    cases = {
      'in step' => [good, 0],
      'missing file' => [{ 'a' => good['a'].reject { |l, _| l == 'de' } }, 1],
      'missing key' => [{ 'a' => good['a'].merge('fr' => { 'top' => 'fr', 'values' => {} }) }, 1],
      'placeholder' => [{ 'a' => good['a'].merge('de' => { 'top' => 'de', 'values' => { 'x' => 'de %{count}' } }) }, 1],
      'top key' => [{ 'a' => good['a'].merge('ja' => { 'top' => 'en', 'values' => { 'x' => 'ja %{n}' } }) }, 1],
      'quote' => [{ 'a' => good['a'].merge('en' => { 'top' => 'en', 'values' => { 'x' => "“en” %{n}" } }) }, 1],
      'french space' => [{ 'a' => good['a'].merge('fr' => { 'top' => 'fr', 'values' => { 'x' => 'fr : %{n}' } }) }, 1],
      'french no-break space' => [{ 'a' => good['a'].merge('fr' => { 'top' => 'fr', 'values' => { 'x' => "fr : %{n}" } }) }, 0]
    }
    failed = cases.reject { |_, (files, expected)| check(files).size == expected }
    failed.each { |name, (files, expected)| puts "self-test NG: #{name} (expected #{expected}, got #{check(files).inspect})" }
    puts "self-test: #{cases.size - failed.size}/#{cases.size} ok"
    failed.empty?
  end
end

if ARGV.include?('--self-test')
  exit(LocaleCheck.self_test ? 0 : 1)
end

dir = File.expand_path('../../config/locales', __dir__)
errors = LocaleCheck.check(LocaleCheck.load_dir(dir))
errors.each { |e| puts e }
puts errors.empty? ? 'locales: ok' : "locales: #{errors.size} problem(s)"
exit(errors.empty? ? 0 : 1)
