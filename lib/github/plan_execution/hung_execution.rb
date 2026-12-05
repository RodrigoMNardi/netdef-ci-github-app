#  SPDX-License-Identifier: BSD-2-Clause
#
#  hung_execution.rb
#  Part of NetDEF CI System
#
#  Copyright (c) 2026 by
#  Network Device Education Foundation, Inc. ("NetDEF")
#
#  frozen_string_literal: true

require_relative '../../bamboo_ci/api'
require_relative '../../bamboo_ci/result'
require_relative '../../bamboo_ci/stop_plan'
require_relative '../../helpers/delayed_job_lookup'
require_relative '../../helpers/github_logger'

module Github
  module PlanExecution
    # An execution closed as hung (TimeoutExecution or the WatchDog, see Finished) may still be running in Bamboo,
    # holding its agents. It is stopped with the same command as ci:rerun, and Bamboo is read again after each
    # attempt: a few minutes after the first, 30 minutes after the second and a few minutes after the last one.
    # When it is still running after MAX_ATTEMPTS, a comment on the Bamboo result says so.
    class HungExecution
      extend BambooCi::Api

      QUEUE = 'timeout_execution'
      CHECK_DELAYS = [5.minutes, 30.minutes, 5.minutes].freeze
      MAX_ATTEMPTS = CHECK_DELAYS.size

      class << self
        def cancel_later(check_suite)
          return if check_suite.bamboo_ci_ref.nil?
          return if pending?(check_suite.id)

          CancelHungExecution.delay(queue: QUEUE).cancel(check_suite.id, 1)
        end

        # Sends the stop and schedules the check of this attempt. Nothing to do once Bamboo no longer runs it.
        def cancel(check_suite_id, attempt)
          check_suite = CheckSuite.find_by(id: check_suite_id)
          return if check_suite.nil?
          return log_stopped(check_suite, attempt) unless BambooCi::Result.active?(check_suite.bamboo_ci_ref)

          stop(check_suite, attempt)

          CancelHungExecution
            .delay(run_at: CHECK_DELAYS[attempt - 1].from_now.utc, queue: QUEUE)
            .verify(check_suite_id, attempt)
        end

        def verify(check_suite_id, attempt)
          check_suite = CheckSuite.find_by(id: check_suite_id)
          return if check_suite.nil?
          return log_stopped(check_suite, attempt) unless BambooCi::Result.active?(check_suite.bamboo_ci_ref)
          return give_up(check_suite) if attempt >= MAX_ATTEMPTS

          cancel(check_suite_id, attempt + 1)
        end

        private

        def pending?(check_suite_id)
          %i[cancel verify].any? do |method|
            DelayedJobLookup.pending(method: method, first_arg: check_suite_id, queue: QUEUE)
                            .where(failed_at: nil).exists?
          end
        end

        def stop(check_suite, attempt)
          accepted = BambooCi::StopPlan.stop_execution(check_suite.bamboo_ci_ref)

          logger.warn("[#{name}] #{check_suite.bamboo_ci_ref} hung: stop #{attempt}/#{MAX_ATTEMPTS} " \
                      "#{accepted ? 'accepted' : 'refused'} by Bamboo")
        end

        def give_up(check_suite)
          logger.error("[#{name}] #{check_suite.bamboo_ci_ref} still running after #{MAX_ATTEMPTS} stops")

          add_comment_to_ci(check_suite.bamboo_ci_ref,
                            "This execution hung and the CI tried to cancel it #{MAX_ATTEMPTS} times without " \
                            'success. It must be stopped manually.')
        end

        def log_stopped(check_suite, attempt)
          logger.info("[#{name}] #{check_suite.bamboo_ci_ref} is no longer running (attempt #{attempt})")
        end

        def logger
          GithubLogger.instance.create('timeout_execution_worker.log', Logger::INFO)
        end
      end
    end
  end
end
