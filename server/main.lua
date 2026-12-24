local errors = Wardlock.checkConfig(Config)
for i = 1, #errors do
  print(("[wardlock] %s"):format(errors[i]))
end
if #errors == 0 then
  print("[wardlock] started")
end
