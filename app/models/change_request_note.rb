class ChangeRequestNote < ApplicationRecord
  belongs_to :change_request
  belongs_to :project_note
end
