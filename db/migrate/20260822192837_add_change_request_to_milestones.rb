class AddChangeRequestToMilestones < ActiveRecord::Migration[8.1]
  def change
    add_reference :milestones, :change_request, null: true, foreign_key: true
  end
end
