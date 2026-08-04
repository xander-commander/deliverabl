class AddOutcomeToMilestones < ActiveRecord::Migration[8.1]
  def change
    add_column :milestones, :outcome, :text
  end
end
