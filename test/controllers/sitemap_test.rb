require "test_helper"

class SitemapTest < ActionDispatch::IntegrationTest
  test "serves a public sitemap and advertises it to crawlers" do
    get "/sitemap.xml"
    assert_response :success
    assert_includes response.body, "https://deliverabl.io/"

    get "/robots.txt"
    assert_response :success
    assert_includes response.body, "Sitemap: https://deliverabl.io/sitemap.xml"
  end
end
