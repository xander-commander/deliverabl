class CreateBuildEnvironments < ActiveRecord::Migration[8.1]
  def change
    create_table :build_environments do |t|
      t.references :autonomous_build, null: false, foreign_key: true, index: { unique: true }
      t.integer :provider, null: false, default: 0
      t.string :external_id
      t.integer :status, null: false, default: 0
      t.string :repo_full_name, null: false
      t.string :branch, null: false
      t.datetime :last_used_at
      t.jsonb :metadata, null: false, default: {}

      t.timestamps
    end
  end
end
