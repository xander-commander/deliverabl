require "yaml"

namespace :ai do
  namespace :benchmark do
    desc "Evaluate one representative input with the current production project-planning configuration"
    task project_plans: :environment do
      unless ENV["CONFIRM_PAID_OPENAI_BENCHMARK"] == "yes"
        abort "Set CONFIRM_PAID_OPENAI_BENCHMARK=yes to authorize the paid representative API requests."
      end

      inputs = YAML.safe_load_file(Rails.root.join("benchmark/ai/project_plan_inputs.yml"))
      sample_id = ENV.fetch("AI_BENCHMARK_SAMPLE", "signalnest_reconstructed")
      sample = inputs.find { |input| input.fetch("id") == sample_id }
      abort "Unknown AI_BENCHMARK_SAMPLE=#{sample_id.inspect}." unless sample
      model = Rails.application.config.x.ai.model

      output_path = Rails.root.join("tmp/ai_project_plan_benchmark_#{Time.current.utc.strftime('%Y%m%dT%H%M%SZ')}.jsonl")
      FileUtils.mkdir_p(output_path.dirname)

      File.open(output_path, "w") do |output|
        record = { sample: sample.fetch("id"), model: model, success: false }
        begin
          result = Rails.application.config.x.ai.client_factory.call.generate(
            instructions: Ai::GenerateProjectPlan::INSTRUCTIONS,
            input: "Current project name: #{sample.fetch('project_name')}\n\nUser context:\n#{sample.fetch('requirements')}",
            schema_name: "deliverabl_project_plan_benchmark",
            schema: Ai::GenerateProjectPlan::SCHEMA,
            feature: :project_plan_benchmark,
            max_output_tokens: Ai::GenerateProjectPlan::MAX_OUTPUT_TOKENS
          )
          milestones = Array(result.data["milestones"])
          usage = result.usage || {}
          record.merge!(
            success: true,
            wall_clock_ms: result.elapsed_ms,
            request_id: result.request_id,
            response_id: result.response_id,
            input_tokens: usage["input_tokens"],
            output_tokens: usage["output_tokens"],
            total_tokens: usage["total_tokens"],
            milestone_count: milestones.size,
            milestone_item_count: milestones.sum { |milestone| Array(milestone["items"]).size },
            structured_validation: valid_project_plan?(result.data),
            estimated_cost_usd: estimated_cost(model, usage),
            plan: result.data
          )
        rescue Ai::Error => error
          record.merge!(error_class: error.class.name, error_code: error.class.name.demodulize.underscore)
        ensure
          output.puts(JSON.generate(record))
          output.flush
          puts JSON.generate(record.except(:plan))
        end
      end

      puts "Benchmark results (including plans for manual quality review): #{output_path}"
    end
  end
end

def valid_project_plan?(data)
  return false unless data.is_a?(Hash) && data.keys.sort == %w[milestones project_title]
  return false unless data["project_title"].nil? || valid_benchmark_name?(data["project_title"], 120)

  milestones = data["milestones"]
  return false unless milestones.is_a?(Array) && (1..Ai::GenerateProjectPlan::MAX_MILESTONES).cover?(milestones.size)

  milestones.all? do |milestone|
    milestone.is_a?(Hash) && milestone.keys.sort == %w[items name] &&
      valid_benchmark_name?(milestone["name"], 120) &&
      milestone["items"].is_a?(Array) && milestone["items"].size <= Ai::GenerateProjectPlan::MAX_ITEMS_PER_MILESTONE &&
      milestone["items"].all? do |item|
        item.is_a?(Hash) && (item.keys - %w[name source_item_ids]).empty? && item.key?("name") &&
          valid_benchmark_name?(item["name"], 160) && Array(item["source_item_ids"]).all? { |id| id.is_a?(Integer) }
      end
  end
end

def valid_benchmark_name?(value, maximum)
  value.is_a?(String) && value == value.strip && value.length.between?(1, maximum)
end

def estimated_cost(model, usage)
  prices_per_million = {
    "gpt-4.1" => { input: 2.00, output: 8.00 },
    "gpt-5.6" => { input: 5.00, output: 30.00 },
    "gpt-5.6-sol" => { input: 5.00, output: 30.00 },
    "gpt-5.6-terra" => { input: 2.00, output: 12.00 }
  }.fetch(model)
  ((usage["input_tokens"].to_i * prices_per_million.fetch(:input) +
    usage["output_tokens"].to_i * prices_per_million.fetch(:output)) / 1_000_000).round(6)
end
