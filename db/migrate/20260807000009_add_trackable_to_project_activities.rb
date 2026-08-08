class AddTrackableToProjectActivities < ActiveRecord::Migration[8.1]
  def change
    add_reference :project_activities, :trackable, polymorphic: true, index: true
  end
end
