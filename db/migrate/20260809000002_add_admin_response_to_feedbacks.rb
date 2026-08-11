class AddAdminResponseToFeedbacks < ActiveRecord::Migration[8.1]
  def change
    add_column :feedbacks, :admin_response, :text
  end
end
