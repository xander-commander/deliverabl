require "zip"

class ProjectResourcesController < ApplicationController
  DOCX_CONTENT_TYPE = "application/vnd.openxmlformats-officedocument.wordprocessingml.document".freeze

  before_action :authenticate_user!
  before_action :set_project
  before_action :require_creator!, only: :destroy

  def show
    @resource = @project.resources.attachments.find(params[:id])
    @preview_kind = preview_kind
    @preview_content = preview_content
  rescue ActiveRecord::RecordNotFound
    head :not_found
  rescue Zip::Error, Nokogiri::XML::SyntaxError
    @preview_kind = :unavailable
  end

  def destroy
    resource = @project.resources.attachments.find(params[:id])
    resource.purge_later
    redirect_to friendly_project_path(@project.creator.username, @project.slug), notice: "Project resource deleted."
  end

  private

  def set_project
    @project = Project.with_attached_resources.find(params[:project_id])
    raise ActiveRecord::RecordNotFound unless @project.creator == current_user || @project.client_authorized?(current_user)
  end

  def require_creator!
    raise ActiveRecord::RecordNotFound unless @project.creator == current_user
  end

  def preview_kind
    return :image if @resource.image?
    return :video if @resource.video?
    return :audio if @resource.audio?
    return :pdf if @resource.content_type == "application/pdf"
    return :docx if @resource.content_type == DOCX_CONTENT_TYPE
    return :text if @resource.content_type&.start_with?("text/")

    :unavailable
  end

  def preview_content
    case @preview_kind
    when :docx then docx_paragraphs
    when :text then @resource.download.encode("UTF-8", invalid: :replace, undef: :replace)
    end
  end

  def docx_paragraphs
    paragraphs = []
    Zip::File.open_buffer(@resource.download) do |archive|
      document = archive.find_entry("word/document.xml")
      raise Zip::Error, "Missing DOCX document content" unless document

      xml = Nokogiri::XML(document.get_input_stream.read) { |config| config.strict.nonet }
      paragraphs = xml.xpath("//w:body/w:p | //w:body/w:tbl/w:tr", "w" => "http://schemas.openxmlformats.org/wordprocessingml/2006/main").filter_map do |node|
        text = node.xpath(".//w:t", "w" => "http://schemas.openxmlformats.org/wordprocessingml/2006/main").map(&:text).join(" ").strip
        text.presence
      end
    end
    paragraphs
  end
end
