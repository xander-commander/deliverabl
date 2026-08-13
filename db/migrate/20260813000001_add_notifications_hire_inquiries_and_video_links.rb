class AddNotificationsHireInquiriesAndVideoLinks < ActiveRecord::Migration[8.0]
  def change
    add_column :milestones, :video_url, :string

    create_table :notifications do |t|
      t.references :user, null: false, foreign_key: true
      t.references :project, null: false, foreign_key: true
      t.references :project_activity, foreign_key: true
      t.string :title, null: false
      t.datetime :read_at
      t.timestamps
    end
    add_index :notifications, [ :user_id, :read_at, :created_at ]

    create_table :hire_inquiries do |t|
      t.string :name, null: false
      t.string :email, null: false
      t.string :company
      t.text :work_needed, null: false
      t.string :budget
      t.string :timeline
      t.timestamps
    end
  end
end
