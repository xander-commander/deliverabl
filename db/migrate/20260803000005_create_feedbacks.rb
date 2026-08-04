class CreateFeedbacks < ActiveRecord::Migration[8.1]
  def change
    create_table :feedbacks do |t|
      t.references :user, null: false, foreign_key: true
      t.integer :category, null: false, default: 0
      t.text :message, null: false
      t.integer :status, null: false, default: 0
      t.timestamps
    end

    add_index :feedbacks, :category
    add_index :feedbacks, :status
  end
end
