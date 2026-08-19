class ReplaceDemoWithShowcaseVideos < ActiveRecord::Migration[8.1]
  def up
    User.reset_column_information
    demo_users = User.where(demo_account: true)
    Notification.where(project_id: Project.where(creator_id: demo_users.select(:id))).delete_all
    demo_users.find_each(&:destroy!)

    remove_index :users, column: [ :demo_account, :demo_expires_at ], if_exists: true
    remove_index :users, :demo_account, if_exists: true
    remove_column :users, :demo_expires_at, :datetime
    remove_column :users, :demo_account, :boolean

    create_table :showcase_videos do |t|
      t.string :title, null: false
      t.text :description, null: false
      t.string :youtube_url, null: false
      t.boolean :published, null: false, default: false
      t.integer :position, null: false, default: 0
      t.timestamps
    end

    add_index :showcase_videos, [ :published, :position ]
  end

  def down
    drop_table :showcase_videos
    add_column :users, :demo_account, :boolean, default: false, null: false
    add_column :users, :demo_expires_at, :datetime
    add_index :users, :demo_account
    add_index :users, [ :demo_account, :demo_expires_at ]
  end
end
