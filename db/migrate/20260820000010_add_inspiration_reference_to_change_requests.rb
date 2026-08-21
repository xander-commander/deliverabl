class AddInspirationReferenceToChangeRequests < ActiveRecord::Migration[8.1]
  def change
    add_column :change_requests, :inspiration_reference, :text
  end
end
