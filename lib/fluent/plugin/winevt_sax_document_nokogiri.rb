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

    attributes = attributes.to_h

    if name == "Provider"
      @result["ProviderName"] = attributes["Name"]
      @result["ProviderGUID"] = attributes["Guid"]
    elsif name == "EventID"
      @result["Qualifiers"] = attributes["Qualifiers"]
    elsif name == "TimeCreated"
      @result["TimeCreated"] = attributes["SystemTime"]
    elsif name == "Correlation"
      @result["ActivityID"] = attributes["ActivityID"]
      @result["RelatedActivityID"] = attributes["RelatedActivityID"]
    elsif name == "Execution"
      @result["ProcessID"] = attributes["ProcessID"]
      @result["ThreadID"] = attributes["ThreadID"]
    elsif name == "Security"
      @result["UserID"] = attributes["UserID"]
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
