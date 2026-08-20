class CreateAutonomousBuilds < ActiveRecord::Migration[8.1]
  def change
    create_table :autonomous_builds do |t|
      t.references :project, null: false, foreign_key: true, index: { unique: true }
      t.integer :state, null: false, default: 0
      t.bigint :current_milestone_id
      t.integer :current_phase_attempt, null: false, default: 0
      t.datetime :phase_started_at
      t.datetime :phase_updated_at
      t.string :blocked_reason
      t.text :blocked_details
      t.string :error_code
      t.bigint :requirements_generation_id
      t.bigint :project_plan_generation_id
      t.datetime :sample_account_created_at
      t.datetime :deployed_at
      t.string :deploy_url
      t.datetime :deployment_health_checked_at
      t.datetime :ready_at
      t.datetime :customer_notified_at
      t.jsonb :metadata, null: false, default: {}

      t.timestamps
    end

    add_foreign_key :autonomous_builds, :milestones, column: :current_milestone_id
    add_foreign_key :autonomous_builds, :ai_generations, column: :requirements_generation_id
    add_foreign_key :autonomous_builds, :ai_generations, column: :project_plan_generation_id
    add_index :autonomous_builds, :current_milestone_id
    add_index :autonomous_builds, :state
  end
end
