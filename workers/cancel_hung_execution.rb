#  SPDX-License-Identifier: BSD-2-Clause
#
#  cancel_hung_execution.rb
#  Part of NetDEF CI System
#
#  Copyright (c) 2026 by
#  Network Device Education Foundation, Inc. ("NetDEF")
#
#  frozen_string_literal: true

require_relative '../config/setup'

# Stops in Bamboo an execution closed as hung (see Github::PlanExecution::HungExecution).
class CancelHungExecution
  def self.cancel(check_suite_id, attempt)
    Github::PlanExecution::HungExecution.cancel(check_suite_id, attempt)
  end

  def self.verify(check_suite_id, attempt)
    Github::PlanExecution::HungExecution.verify(check_suite_id, attempt)
  end
end
