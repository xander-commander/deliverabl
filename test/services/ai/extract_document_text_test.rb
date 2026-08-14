require "test_helper"

class Ai::ExtractDocumentTextTest < ActiveSupport::TestCase
  Page = Struct.new(:text)
  Reader = Struct.new(:pages)

  test "extracts and reuses private blob metadata without reopening the PDF" do
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("not parsed because the reader is stubbed"),
      filename: "requirements.pdf",
      content_type: "application/pdf"
    )
    calls = 0
    build_reader = lambda do |_path|
      calls += 1
      Reader.new([ Page.new("Account setup\nTeam invitations"), Page.new("Reporting") ])
    end

    original_new = PDF::Reader.method(:new)
    PDF::Reader.define_singleton_method(:new, build_reader)
    begin
      first = Ai::ExtractDocumentText.new(blob).call
      second = Ai::ExtractDocumentText.new(blob.reload).call

      assert_equal "Account setup\nTeam invitations\nReporting", first.text
      assert_not first.cache_hit
      assert_equal first.text, second.text
      assert second.cache_hit
    ensure
      PDF::Reader.define_singleton_method(:new, original_new)
    end

    assert_equal 1, calls
    assert_equal Ai::ExtractDocumentText::CACHE_VERSION, blob.reload.metadata[Ai::ExtractDocumentText::CACHE_VERSION_KEY]
  end
end
