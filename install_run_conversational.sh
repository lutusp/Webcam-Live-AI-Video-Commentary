#!/usr/bin/env bash

clear

quit_app() {
  echo "Exiting ..."
  [[ -v PID ]] && kill $PID
}

# kill app on Ctrl+C or normal exit

trap quit_app EXIT

vm=".venv"

[[ -d $vm ]] || {
  echo "Creating virtual machine ..."
  python3 -m venv $vm
}

echo "Activating virtual machine ..."
source $vm/bin/activate

echo "Installing program requirements ..."

python3 -m pip install --upgrade -q pip
python3 -m pip install -q -r requirements.txt

voicepath="piper_voices/amy"

[[ -d $voicepath ]] || {
  (
    echo "Installing Piper voice: amy ..."
    mkdir $voicepath
    cd $voicepath
    python3 -m piper.download_voices en_US-amy-medium
  )
}

echo "Launching Webcam Live Video Processor (Conversational) ..."
python3 ./webcam_processor_conversational.py &
export PID=$!

echo -e "*** Press Enter or Ctrl+C to close Webcam Live. ***\n"
read