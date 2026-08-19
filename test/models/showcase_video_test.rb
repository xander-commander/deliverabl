require "test_helper"

class ShowcaseVideoTest < ActiveSupport::TestCase
  test "extracts video ids from supported YouTube URLs" do
    assert_equal "dQw4w9WgXcQ", ShowcaseVideo.video_id_from("https://www.youtube.com/watch?v=dQw4w9WgXcQ&feature=share")
    assert_equal "dQw4w9WgXcQ", ShowcaseVideo.video_id_from("https://youtu.be/dQw4w9WgXcQ?t=12")
    assert_equal "dQw4w9WgXcQ", ShowcaseVideo.video_id_from("https://youtube.com/shorts/dQw4w9WgXcQ")
  end

  test "rejects arbitrary URLs and malformed video ids" do
    video = ShowcaseVideo.new(title: "Unsafe", description: "Not YouTube", youtube_url: "https://example.com/watch?v=dQw4w9WgXcQ", position: 1)

    assert_not video.valid?
    assert_includes video.errors[:youtube_url], "must be a valid YouTube watch, short, or youtu.be URL"
  end

  test "creates a privacy-enhanced embed URL" do
    video = ShowcaseVideo.new(youtube_url: "https://youtu.be/dQw4w9WgXcQ")

    assert_equal "https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ", video.embed_url
  end
end
