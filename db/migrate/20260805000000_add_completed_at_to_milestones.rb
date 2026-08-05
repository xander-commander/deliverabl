class AddCompletedAtToMilestones < ActiveRecord::Migration[8.1]
  def up
    add_column :milestones, :completed_at, :datetime
    execute "UPDATE milestones SET completed_at = updated_at WHERE status = 2"
  end

  def down
    remove_column :milestones, :completed_at
  end
end
