module Admin
  class ShowcaseVideosController < BaseController
    before_action :set_showcase_video, only: [ :edit, :update, :destroy ]

    def index
      @showcase_videos = ShowcaseVideo.display_order
    end

    def new
      @showcase_video = ShowcaseVideo.new(position: next_position)
    end

    def create
      @showcase_video = ShowcaseVideo.new(showcase_video_params)
      if @showcase_video.save
        redirect_to admin_showcase_videos_path, notice: "Showcase video added."
      else
        render :new, status: :unprocessable_content
      end
    end

    def edit
    end

    def update
      if @showcase_video.update(showcase_video_params)
        redirect_to admin_showcase_videos_path, notice: "Showcase video updated."
      else
        render :edit, status: :unprocessable_content
      end
    end

    def destroy
      @showcase_video.destroy!
      redirect_to admin_showcase_videos_path, notice: "Showcase video deleted."
    end

    private

    def set_showcase_video
      @showcase_video = ShowcaseVideo.find(params[:id])
    end

    def showcase_video_params
      params.require(:showcase_video).permit(:title, :description, :youtube_url, :published, :position)
    end

    def next_position
      ShowcaseVideo.maximum(:position).to_i + 1
    end
  end
end
