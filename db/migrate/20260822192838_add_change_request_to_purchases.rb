class AddChangeRequestToPurchases < ActiveRecord::Migration[8.1]
  def change
    add_reference :purchases, :change_request, null: true, foreign_key: true
  end
end
