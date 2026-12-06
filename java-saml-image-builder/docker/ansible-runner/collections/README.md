Optional: put collection tarballs here to build the runner image without
internet access to Ansible Galaxy. Download them (dependencies included)
on a machine that has access:

    ansible-galaxy collection download -r ../requirements.yml -p .

community.docker needs community.library_inventory_filtering_v1, which the
command above fetches too. When this folder has no *.tar.gz files the
image build installs from Galaxy as normal.
