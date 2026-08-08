class RemoveGoalAndOutcomeFromMilestones < ActiveRecord::Migration[8.1]
  def change
    remove_column :milestones, :goal, :text
    remove_column :milestones, :outcome, :text
  end
end
