-- Minimal loader check. If this closes the client, the problem is not the probe.
print("[probe] hello from jsDelivr")
if writefile then
    pcall(writefile, "MaM2_hello.txt", "ok")
end
print("[probe] hello done")
