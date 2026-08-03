# frozen_string_literal: true

class AddProfileAndTermsToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :full_name, :string, null: false, default: ""
    add_column :users, :terms_accepted_at, :datetime
    add_column :users, :terms_version, :string
  end
end
