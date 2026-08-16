module ApplicationHelper
  def deadline_distance_label(deadline)
    return if deadline.blank?

    days = (deadline - Date.current).to_i
    return "Today" if days.zero?
    return "1 day away" if days == 1
    return "#{days} days away" if days.positive?
    return "1 day ago" if days == -1

    "#{days.abs} days ago"
  end

  def planning_source_reference_label(reference)
    source = reference.with_indifferent_access
    label = source[:filename].presence || source[:source_kind].to_s.humanize
    label += " · row #{source[:row_number]}" if source[:row_number].present?
    label += " · #{source[:source_item]}" if source[:source_item].present?
    label += " · imported status: #{source[:imported_status]}" if source[:imported_status].present?
    label += " · supporting visual evidence" if source[:source_kind] == "image"
    label
  end
end
