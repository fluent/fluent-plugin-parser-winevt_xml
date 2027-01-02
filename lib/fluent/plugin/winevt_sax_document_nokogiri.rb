require 'nokogiri'

class WinevtXMLDocumentNokogiri < Nokogiri::XML::SAX::Document
  def initialize(preserve_qualifiers)
    @stack = []
    @result = {}
    @preserve_qualifiers = preserve_qualifiers
    super()
  end

  def MAKELONG(low, high)
    (low & 0xffff) | (high & 0xffff) << 16
  end

  def event_id
    if @result.has_key?("Qualifiers")
      qualifiers = @result.delete("Qualifiers")
      event_id = @result['EventID']
      event_id = MAKELONG(event_id.to_i, qualifiers.to_i)
      @result['EventID'] = event_id.to_s
    else
      @result['EventID']
    end
  end

  def result
    return @result if @preserve_qualifiers

    if @result
      @result['EventID'] = event_id
    end
    @result
  end

  def start_document
  end

  def start_element(name, attributes = [])
    @stack << name
    return unless in_system?

    # libxml2 passes "&" in attribute values as "&#38;".
    attributes = attributes.map { |key, value| [key, value&.gsub("&#38;", "&")] }

    if name == "Provider"
      @result["ProviderName"] = attributes[0][1] rescue nil
      @result["ProviderGUID"] = attributes[1][1] rescue nil
    elsif name == "EventID"
      @result["Qualifiers"] = attributes[0][1] rescue nil
    elsif name == "TimeCreated"
      @result["TimeCreated"] = attributes[0][1] rescue nil
    elsif name == "Correlation"
      @result["ActivityID"] = attributes[0][1] rescue nil
      @result["RelatedActivityID"] = attributes[1][1] rescue nil
    elsif name == "Execution"
      @result["ProcessID"] = attributes[0][1] rescue nil
      @result["ThreadID"] = attributes[1][1] rescue nil
    elsif name == "Security"
      @result["UserID"] = attributes[0][1] rescue nil
    end
  end

  def characters(string)
    return unless in_system?

    element = @stack.last

    if /^EventID|Level|Task|Opcode|Keywords|EventRecordID|
        ActivityID|Channel|Computer|Security|Version$/ === element
      @result[element] = string
    end
  end

  def end_element(name, attributes = [])
    @stack.pop
  end

  def end_document
  end

  private

  # Nokogiri passes element names with their namespace prefix.
  def in_system?
    return false unless /(\A|:)System\z/.match?(@stack[-2])

    event = @stack.index { |name| /(\A|:)Event\z/.match?(name) }
    event.nil? || event == @stack.size - 3
  end
end
