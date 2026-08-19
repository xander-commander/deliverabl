class ShowcaseVideo < ApplicationRecord
  YOUTUBE_HOSTS = %w[youtube.com www.youtube.com m.youtube.com youtu.be].freeze
  VIDEO_ID_FORMAT = /\A[A-Za-z0-9_-]{11}\z/

  scope :published, -> { where(published: true) }
  scope :display_order, -> { order(:position, :id) }

  validates :title, presence: true, length: { maximum: 120 }
  validates :description, presence: true, length: { maximum: 500 }
  validates :youtube_url, presence: true, length: { maximum: 2_048 }
  validates :position, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :youtube_url_is_supported

  before_validation :normalize_youtube_url

  def youtube_video_id
    self.class.video_id_from(youtube_url)
  end

  def embed_url
    "https://www.youtube-nocookie.com/embed/#{youtube_video_id}"
  end

  def self.video_id_from(value)
    uri = URI.parse(value.to_s.strip)
    return unless uri.is_a?(URI::HTTP) && uri.host&.downcase.in?(YOUTUBE_HOSTS)

    host = uri.host.downcase
    id = if host == "youtu.be"
      uri.path.split("/").reject(&:blank?).first
    elsif uri.path == "/watch"
      Rack::Utils.parse_query(uri.query)["v"]
    elsif uri.path.match?(%r{\A/(?:embed|shorts)/[^/]+})
      uri.path.split("/")[2]
    end
    id if id&.match?(VIDEO_ID_FORMAT)
  rescue URI::InvalidURIError
    nil
  end

  private

  def normalize_youtube_url
    self.youtube_url = youtube_url.to_s.strip
  end

  def youtube_url_is_supported
    return if youtube_url.blank? || youtube_video_id.present?

    errors.add(:youtube_url, "must be a valid YouTube watch, short, or youtu.be URL")
  end
end
