module Oxidized
  module API
    module Helpers
      # Fleet summary for the /nodes/summary page
      module Summary
        RECENT_FAILURES = 20

        private

        # Summary of every node, computed from the nodes in memory: their last
        # run, their statistics and their last error.
        def nodes_summary(nodes, up_to_date_days, now = Time.now.utc)
          entries = []
          nodes.each { |node| entries << summary_entry(node) }
          limit = now - (up_to_date_days * 86_400)
          entries.each { |e| e[:up_to_date] = !e[:last_success].nil? && e[:last_success] >= limit }

          runs = entries.flat_map { |e| e[:runs] }
          {
            generated_at: now,
            up_to_date_days: up_to_date_days,
            total: entries.size,
            up_to_date: entries.count { |e| e[:up_to_date] },
            outdated: entries.count { |e| e[:last_success] && !e[:up_to_date] },
            never: entries.count { |e| e[:last_success].nil? },
            failing: entries.count { |e| e[:failing] },
            last_run: entries.filter_map { |e| e[:last_end] }.max,
            avg_time: runs.empty? ? 0.0 : runs.sum { |r| r[:time].to_f } / runs.size,
            by_group: summary_counts(entries, :group),
            by_model: summary_counts(entries, :model),
            failing_nodes: summary_failing(entries),
            recent_failures: summary_recent_failures(entries),
            later_credentials: summary_later_credentials(entries)
          }
        end

        def summary_entry(node)
          history = node.stats.get || {}
          runs = history.except(:counter).flat_map do |status, list|
            list.map { |run| run.merge(status: status.to_s) }
          end
          last = node.last
          last_status = last&.status&.to_s
          {
            name: node.name,
            group: node.group || 'default',
            model: node.model.class.to_s,
            last_status: last_status,
            last_end: last&.end,
            last_success: runs.select { |r| r[:status] == 'success' }.filter_map { |r| r[:end] }.max,
            failing: !last_status.nil? && last_status != 'success',
            err_type: node.err_type,
            err_reason: node.err_reason,
            auth_index: node.respond_to?(:auth_index) ? node.auth_index : nil,
            runs: runs
          }
        end

        # { name => { total:, up_to_date:, failing: } }, sorted by name
        def summary_counts(entries, key)
          entries.group_by { |e| e[key].to_s }.sort.to_h do |name, list|
            [name, { total: list.size,
                     up_to_date: list.count { |e| e[:up_to_date] },
                     failing: list.count { |e| e[:failing] } }]
          end
        end

        def summary_failing(entries)
          entries.select { |e| e[:failing] }.sort_by { |e| e[:last_end] || Time.at(0) }.reverse.map do |e|
            e.slice(:name, :group, :model, :last_status, :last_end, :last_success, :err_type, :err_reason)
          end
        end

        def summary_recent_failures(entries)
          failures = entries.flat_map do |e|
            e[:runs].reject { |r| r[:status] == 'success' }.map do |r|
              { name: e[:name], group: e[:group], status: r[:status], end: r[:end] }
            end
          end
          failures.select { |f| f[:end] }.sort_by { |f| f[:end] }.reverse.first(RECENT_FAILURES)
        end

        # Nodes whose last successful login did not use the first credentials
        def summary_later_credentials(entries)
          entries.select { |e| e[:auth_index].to_i.positive? && !e[:failing] }.map do |e|
            e.slice(:name, :group, :model, :auth_index)
          end
        end
      end
    end
  end
end
