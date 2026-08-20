class RenameProjectSecretsValueColumn < ActiveRecord::Migration[8.1]
  def change
    rename_column :project_secrets, :value_ciphertext, :value
  end
end
