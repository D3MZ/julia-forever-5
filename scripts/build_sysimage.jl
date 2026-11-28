using PackageCompiler, Libdl, SHA

# Control compilation memory independently of the application's worker threads.
get!(ENV, "JULIA_IMAGE_THREADS", "1")
get!(ENV, "JULIA_HEAP_SIZE_HINT", "2G")
root = dirname(@__DIR__)
output = abspath(get(ARGS, 1, joinpath(root, "build", "juliaforever.$(Libdl.dlext)")))
mkpath(dirname(output))
sources = sort(vcat([joinpath(folder, name) for (folder, _, names) in walkdir(joinpath(root, "src")) for name in names if endswith(name, ".jl")], [joinpath(root, "Project.toml"), joinpath(root, "Manifest.toml")]))
fingerprint() = join((bytes2hex(open(sha256, path)) * "  " * relpath(path, root) for path in sources), '\n') * "\n"
before = fingerprint()
trace = abspath(get(ARGS, 2, joinpath(root, "build", "terminal-trace.jl")))
@info "Building terminal system image" julia=VERSION compiler=Base.pkgversion(PackageCompiler) image_threads=ENV["JULIA_IMAGE_THREADS"] heap_hint=ENV["JULIA_HEAP_SIZE_HINT"] output trace
flush(stderr)

# Keep the compiler: newly generated component methods must remain executable.
# The workload includes input, drawing, flushing, submission and component edits.
create_sysimage([:JuliaForever5]; project=root, sysimage_path=output,
    precompile_execution_file=joinpath(@__DIR__, "terminal_workload.jl"),
    precompile_statements_file=isfile(trace) ? [trace] : String[],
    incremental=false, cpu_target=get(ENV, "JULIA_CPU_TARGET", "generic"))

@assert fingerprint() == before "Source changed during compilation; rebuild the system image."
write(joinpath(dirname(output), "juliaforever.sources"), before)
write(joinpath(dirname(output), "juliaforever.version"), "julia version $VERSION\n")
@info "Terminal system image ready" output
