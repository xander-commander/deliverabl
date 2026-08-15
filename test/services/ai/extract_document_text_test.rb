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

  test "extracts readable rows from CSV files" do
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("Feature,Owner,Status\r\nClient portal,Sam,Planned\r\n\"Reports, exports\",Lee,Next\r\n\"Quoted \"\"name\"\"\",\"Line one\nLine two\",Later"),
      filename: "roadmap.csv",
      content_type: "text/csv"
    )

    result = Ai::ExtractDocumentText.new(blob).call

    assert_equal "Feature | Owner | Status\nClient portal | Sam | Planned\nReports, exports | Lee | Next\nQuoted \"name\" | Line one\nLine two | Later", result.text
    assert_not result.cache_hit
  end

  test "normalizes only explicit CSV completion statuses" do
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("Summary,Status\nOne,Done\nTwo,Complete\nThree,Completed\nFour,Closed\nFive,In Review\nSix,Resolved\nSeven,To Do"),
      filename: "status-import.csv",
      content_type: "text/csv"
    )

    items = Ai::ExtractDocumentText.new(blob).call.source_items

    assert_equal [ true, true, true, true, false, false, false ], items.map { |item| item.fetch("completed") }
    assert_equal [ 2, 3, 4, 5, 6, 7, 8 ], items.map { |item| item.fetch("row_number") }
    assert_equal "In Review", items.fifth.fetch("imported_status")
  end
end
