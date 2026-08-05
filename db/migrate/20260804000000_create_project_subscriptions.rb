class CreateProjectSubscriptions < ActiveRecord::Migration[8.1]
  def change
    create_table :project_subscriptions do |t|
      t.references :project, null: false, foreign_key: true
      t.string :email, null: false

      t.timestamps
    end

    add_index :project_subscriptions, [ :project_id, :email ], unique: true
  end
end
