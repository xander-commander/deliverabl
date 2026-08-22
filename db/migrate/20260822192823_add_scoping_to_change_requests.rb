class AddScopingToChangeRequests < ActiveRecord::Migration[8.1]
  def change
    add_column :change_requests, :scope_summary, :text
    add_column :change_requests, :scoped_item_names, :text, array: true, default: [], null: false
    add_column :change_requests, :scoped_at, :datetime
  end
end
