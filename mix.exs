defmodule QOrchestrator.MixProject do
  use Mix.Project

  def project do
    [
      app: :qorchestrator,
      version: "0.1.0",
      elixir: "~> 1.17",
      start_permanent: Mix.env() == :prod,
      deps: [],
      aliases: [check: ["format --check-formatted", "test"]]
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      mod: {QOrchestrator.Application, []}
    ]
  end
end
