require "test_helper"

class Admin::ShowcaseVideosControllerTest < ActionDispatch::IntegrationTest
  setup do
    @video = ShowcaseVideo.create!(title: "Client portal", description: "A guided tour of a client portal build.", youtube_url: "https://youtu.be/dQw4w9WgXcQ", published: true, position: 2)
  end

  test "admin manages showcase videos" do
    sign_in users(:admin)

    get admin_showcase_videos_url
    assert_response :success
    assert_select "h1", "Showcase videos"

    assert_difference("ShowcaseVideo.count", 1) do
      post admin_showcase_videos_url, params: { showcase_video: { title: "SaaS build", description: "A SaaS product walkthrough.", youtube_url: "https://www.youtube.com/watch?v=9bZkp7q19f0", published: false, position: 1 } }
    end

    patch admin_showcase_video_url(@video), params: { showcase_video: { title: "Updated portal", description: @video.description, youtube_url: @video.youtube_url, published: false, position: 3 } }
    assert_redirected_to admin_showcase_videos_url
    assert_equal [ "Updated portal", false, 3 ], @video.reload.values_at(:title, :published, :position)

    assert_difference("ShowcaseVideo.count", -1) { delete admin_showcase_video_url(@video) }
  end

  test "non-admin cannot access showcase management" do
    sign_in users(:one)

    get admin_showcase_videos_url
    assert_redirected_to dashboard_url
  end
end
