class RenameMilestoneDescriptionToGoal < ActiveRecord::Migration[8.1]
  def change
    rename_column :milestones, :description, :goal
  end
end
