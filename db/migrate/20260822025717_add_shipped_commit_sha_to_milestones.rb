class AddShippedCommitShaToMilestones < ActiveRecord::Migration[8.1]
  def change
    add_column :milestones, :shipped_commit_sha, :string
  end
end
