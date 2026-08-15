class SiteSetting < ApplicationRecord
  def self.current
    find_or_create_by!(id: 1)
  end
end
