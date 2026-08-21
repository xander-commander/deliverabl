class AddQuestionsToChangeRequests < ActiveRecord::Migration[8.1]
  def change
    rename_column :change_requests, :body, :description
    add_column :change_requests, :desired_outcome, :text
    add_column :change_requests, :preserve_notes, :text
  end
end
