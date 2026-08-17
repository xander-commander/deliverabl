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
end
