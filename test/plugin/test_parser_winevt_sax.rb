require_relative '../helper'

class WinevtSAXparserTest < Test::Unit::TestCase

  CONFIG = %[]

  def create_driver(conf = CONFIG)
    Fluent::Test::Driver::Parser.new(Fluent::Plugin::WinevtSAXparser).configure(conf)
  end

  class ParseTest < self
    def setup
      Fluent::Test.setup
      @xml = File.open(File.join(__dir__, "..", "data", "eventlog.xml"))
    end

    def teardown
      @xml.close
    end

    data(
      "auto" => [%[parser auto], true],
      "nokogiri" => [%[parser nokogiri], true],
      "rexml" => [%[parser rexml], false]
    )
    def test_parse(data)
      config, expected_use_nokogiri = data
      d = create_driver(CONFIG + config)
      @xml = File.open(File.join(__dir__, "..", "data", "eventlog.xml"))
      expected = {"ProviderName"      => "Microsoft-Windows-Security-Auditing",
                  "ProviderGUID"      => "{54849625-5478-4994-A5BA-3E3B0328C30D}",
                  "EventID"           => "4624",
                  "Qualifiers"        => nil,
                  "Level"             => "0",
                  "Task"              => "12544",
                  "Opcode"            => "0",
                  "Keywords"          => "0x8020000000000000",
                  "TimeCreated"       => "2019-06-13T09:21:23.345889600Z",
                  "EventRecordID"     => "80688",
                  "ActivityID"        => "{587F0743-1F71-0006-5007-7F58711FD501}",
                  "RelatedActivityID" => nil,
                  "ProcessID"         => "912",
                  "ThreadID"          => "24708",
                  "Channel"           => "Security",
                  "Computer"          => "Fluentd-Developing-Windows",
                  "UserID"            => nil,
                  "Version"           => "2",}
      d.instance.parse(@xml) do |time, record|
        assert_equal(expected, record)
      end

      assert_true(d.instance.winevt_xml?)
      assert_equal(expected_use_nokogiri, d.instance.instance_variable_get(:@use_nokogiri))
    end
  end

  class QualifiersTest < self
    def setup
      @xml = File.open(File.join(__dir__, "..", "data", "eventlog-with-qualifiers.xml"))
    end

    def teardown
      @xml.close
    end

    data(
      "auto" => [%[parser auto], true],
      "nokogiri" => [%[parser nokogiri], true],
      "rexml" => [%[parser rexml], false]
    )
    def test_parse_without_qualifiers(data)
      config, expected_use_nokogiri = data
      d = create_driver(CONFIG + config + %[\npreserve_qualifiers false])
      expected = {"ActivityID"        => nil,
                  "Channel"           => "Application",
                  "Computer"          => "DESKTOP-G457RDR",
                  "EventID"           => "3221241866",
                  "EventRecordID"     => "150731",
                  "Keywords"          => "0x80000000000000",
                  "Level"             => "4",
                  "Opcode"            => "0",
                  "ProcessID"         => "0",
                  "ProviderGUID"      => "{E23B33B0-C8C9-472C-A5F9-F2BDFEA0F156}",
                  "ProviderName"      => "Microsoft-Windows-Security-SPP",
                  "RelatedActivityID" => nil,
                  "Task"              => "0",
                  "ThreadID"          => "0",
                  "TimeCreated"       => "2020-01-16T09:57:18.013693700Z",
                  "UserID"            => nil,
                  "Version"           => "0"}
      d.instance.parse(@xml) do |time, record|
        assert_equal(expected, record)
      end

      assert_true(d.instance.winevt_xml?)
      assert_equal(expected_use_nokogiri, d.instance.instance_variable_get(:@use_nokogiri))
    end
  end

  class AttributeTest < self
    ELEMENTS = {
      "without Guid" => [
        "<Provider Name='N' EventSourceName='S'/>",
        {"ProviderName" => "N", "ProviderGUID" => nil}
      ],
      "reversed order" => [
        "<Provider Guid='{G}' Name='N'/>",
        {"ProviderName" => "N", "ProviderGUID" => "{G}"}
      ],
      "namespace declaration" => [
        "<Provider xmlns='http://schemas.microsoft.com/win/2004/08/events/event' Name='N' Guid='{G}'/>",
        {"ProviderName" => "N", "ProviderGUID" => "{G}"}
      ],
      "only RelatedActivityID" => [
        "<Correlation RelatedActivityID='{R}'/>",
        {"ActivityID" => nil, "RelatedActivityID" => "{R}"}
      ],
      "Execution in reversed order" => [
        "<Execution ThreadID='2' ProcessID='1'/>",
        {"ProcessID" => "1", "ThreadID" => "2"}
      ],
      "Security" => [
        "<Security xmlns:x='urn:x' UserID='S-1-5-18'/>",
        {"UserID" => "S-1-5-18"}
      ],
    }

    data(:parser, ["nokogiri", "rexml"])
    data(:element, ELEMENTS.keys)
    def test_read_by_name(data)
      element, expected = ELEMENTS[data[:element]]

      record = nil
      create_driver("parser #{data[:parser]}").instance.parse("<Event><System>#{element}</System></Event>") { |_time, r| record = r }

      assert_equal(expected, record)
    end
  end

  class ElementsOutsideSystemTest < self
    SECTIONS = {
      "RenderingInfo" => <<~XML,
        <RenderingInfo Culture='en-US'>
          <Message>An account was successfully logged on.</Message>
          <Level>Information</Level>
          <Task>Logon</Task>
          <Opcode>Info</Opcode>
          <Channel>Security</Channel>
          <Provider>Microsoft Windows security auditing.</Provider>
          <Keywords><Keyword>Audit Success</Keyword></Keywords>
        </RenderingInfo>
      XML
      "UserData" => <<~XML,
        <UserData>
          <LogFileCleared xmlns='http://manifests.microsoft.com/win/2004/08/windows/eventlog'>
            <Channel>Application</Channel>
          </LogFileCleared>
        </UserData>
      XML
    }

    data(:parser, ["auto", "nokogiri", "rexml"])
    data(:section, SECTIONS.keys)
    def test_ignored(data)
      d = create_driver("parser #{data[:parser]}")
      xml = File.read(File.join(__dir__, "..", "data", "eventlog.xml"))

      expected = nil
      d.instance.parse(xml) { |_time, record| expected = record }
      actual = nil
      d.instance.parse(xml.sub("</Event>", "#{SECTIONS[data[:section]]}</Event>")) { |_time, record| actual = record }

      assert_equal("Microsoft-Windows-Security-Auditing", actual["ProviderName"])
      assert_equal(expected, actual)
    end
  end

  class EventLocationTest < self
    def xml
      File.read(File.join(__dir__, "..", "data", "eventlog.xml"))
    end

    def parse(parser, text)
      record = nil
      create_driver("parser #{parser}").instance.parse(text) { |_time, r| record = r }
      record
    end

    data("nokogiri" => "nokogiri", "rexml" => "rexml")
    def test_prefixed_system(parser)
      ns = "http://schemas.microsoft.com/win/2004/08/events/event"
      text = xml.sub("<System>", "<e:System xmlns:e='#{ns}'>").sub("</System>", "</e:System>")
      assert_equal(parse(parser, xml), parse(parser, text))
    end

    data("nokogiri" => "nokogiri", "rexml" => "rexml")
    def test_nested_event(parser)
      nested = "<UserData><Event><System><Provider Name='Nested'/><Level>9</Level><Channel>Nested</Channel></System></Event></UserData>"
      assert_equal(parse(parser, xml), parse(parser, xml.sub("</Event>", "#{nested}</Event>")))
    end

    data("nokogiri" => "nokogiri", "rexml" => "rexml")
    def test_system_without_event(parser)
      assert_equal(parse(parser, xml), parse(parser, xml[%r{<System>.*</System>}m]))
    end

    data("nokogiri" => "nokogiri", "rexml" => "rexml")
    def test_wrapped_event(parser)
      assert_equal(parse(parser, xml), parse(parser, "<Events>#{xml}</Events>"))
    end
  end
end
