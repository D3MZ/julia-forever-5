using TOML, SHA
import Tachikoma

root = pwd()
push!(LOAD_PATH, joinpath(root, "recording"))
import FreeTypeAbstraction, ColorTypes

directory = @__DIR__
report = TOML.parsefile(joinpath(directory, "recording.toml"))
@assert report["source"] == readchomp(`git -C $root rev-parse HEAD`)
@assert report["dirty"] == false
recording = joinpath(directory, "terminal-wide.tach")
recordinghash = bytes2hex(open(sha256, recording))
recordingmetadata = only(filter(item -> item["file"] == "terminal-wide.tach", report["recordings"]))
@assert recordinghash == recordingmetadata["sha256"]
width, height, cells, timestamps, pixels = Tachikoma.load_tach(recording)
@assert length(cells) == length(timestamps) == recordingmetadata["frames"]
font = "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf"
output = joinpath(directory, "terminal-wide.gif")
println("Exporting all $(length(cells)) native frames at $(width * 10) × $(height * 20) pixels")
Tachikoma.export_gif_from_snapshots(output, width, height, cells, timestamps;
    pixel_snapshots=pixels, font_path=font, font_size=16, cell_w=10, cell_h=20)
@assert bytes2hex(open(sha256, recording)) == recordinghash
metadata = Dict(
    "source" => report["source"],
    "julia" => string(VERSION),
    "tachikoma" => string(Base.pkgversion(Tachikoma)),
    "recording" => basename(recording),
    "recording_sha256" => recordinghash,
    "gif" => basename(output),
    "gif_sha256" => bytes2hex(open(sha256, output)),
    "gif_bytes" => filesize(output),
    "input_frames" => length(cells),
    "native_first_seconds" => first(timestamps),
    "native_last_seconds" => last(timestamps),
    "width" => width * 10,
    "height" => height * 20,
    "cell_width" => 10,
    "cell_height" => 20,
    "font_size" => 16,
    "font" => font,
    "font_sha256" => bytes2hex(open(sha256, font)),
    "timestamps_modified" => false,
    "fps_override" => false,
    "timing" => "Native exporter: 10 ms GIF units with 20 ms minimum frame delay; identical frames may be coalesced; initial native timestamp offset is not represented",
    "colors" => "Native per-frame 256-color quantization; GIF is a viewing derivative, not pixel-identical evidence",
)
open(joinpath(directory, "gif-export.toml"), "w") do stream
    TOML.print(stream, metadata)
end
println("Exported $(filesize(output)) bytes; native recording hash unchanged")
