# Read into testScripts that wait for a greeter to draw (#2337): a screen whose
# OCR is the boot console is not the greeter, and keys typed there are lost.
def greeter_drawn(text):
    console = ("Started ", "Finished ", "Starting ", "Reached target")
    return bool(text) and not any(word in text for word in console)
