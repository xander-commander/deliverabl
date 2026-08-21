class CreateDeployments < ActiveRecord::Migration[8.1]
  def change
    create_table :deployments do |t|
      t.references :autonomous_build, null: false, foreign_key: true, index: { unique: true }
      t.integer :provider, null: false, default: 0
      t.string :plan
      t.string :region
      t.string :external_service_id
      t.string :external_database_id
      t.integer :status, null: false, default: 0
      t.string :url
      t.datetime :health_checked_at
      t.jsonb :metadata, null: false, default: {}

      t.timestamps
    end
  end
end
