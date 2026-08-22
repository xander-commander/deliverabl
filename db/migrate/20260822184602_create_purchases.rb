class CreatePurchases < ActiveRecord::Migration[8.1]
  def change
    create_table :purchases do |t|
      t.integer :kind, null: false
      t.integer :status, null: false, default: 0
      t.integer :amount_cents, null: false
      t.string :currency, null: false, default: "usd"
      t.string :stripe_checkout_session_id
      t.string :stripe_subscription_id
      t.datetime :consented_at
      t.string :terms_version
      t.string :refund_policy_version
      t.integer :product_price_cents
      t.integer :subscription_price_cents
      t.string :billing_interval
      t.references :project, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true

      t.timestamps
    end
    add_index :purchases, :stripe_checkout_session_id, unique: true
  end
end
