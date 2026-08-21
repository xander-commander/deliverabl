class AddKindToChangeRequests < ActiveRecord::Migration[8.1]
  def change
    add_column :change_requests, :kind, :integer, null: false, default: 0
  end
end
